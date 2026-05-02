public with sharing class OCRController {

    private static OCR_Config__mdt getConfig() {
        return [
            SELECT App_Id__c, App_Secret__c, Token_URL__c, Base_URL__c
            FROM OCR_Config__mdt
            WHERE DeveloperName = 'OCR_Config'
            LIMIT 1
        ];
    }

    // ─── Token Cache (per transaction) ───
    private static String cachedToken;

    // ─── Get Token (internal only) ───
    private static String fetchToken() {
        if (!String.isBlank(cachedToken)) return cachedToken;
        OCR_Config__mdt config = getConfig();
        HttpRequest req = new HttpRequest();
        req.setEndpoint(config.Token_URL__c);
        req.setMethod('POST');
        req.setHeader('Content-Type', 'application/x-www-form-urlencoded');
        req.setBody(
            'grant_type=client_credentials' +
            '&client_id='     + EncodingUtil.urlEncode(config.App_Id__c,     'UTF-8') +
            '&client_secret=' + EncodingUtil.urlEncode(config.App_Secret__c, 'UTF-8') +
            '&scope=Du.Digitization.Api%20Du.Extraction.Api'
        );
        req.setTimeout(30000);
        HttpResponse res = new Http().send(req);
        if (res.getStatusCode() != 200) {
            throw new AuraHandledException('Token failed (' + res.getStatusCode() + '): ' + res.getBody());
        }
        cachedToken = (String)((Map<String,Object>)JSON.deserializeUntyped(res.getBody())).get('access_token');
        return cachedToken;
    }

    // ─── Step 2: Digitize document (internal) ───
    private static String digitizeDocumentInternal(String base64Data, String contentType) {
        if (String.isBlank(base64Data)) throw new AuraHandledException('base64Data is empty');

        String cleanBase64 = base64Data.replaceAll('\\s+', '');
        Blob fileBlob = EncodingUtil.base64Decode(cleanBase64);

        String ext      = contentType != null && contentType.contains('pdf') ? 'pdf' :
                          contentType != null && contentType.contains('png') ? 'png' : 'jpg';
        String fileName = 'bill.' + ext;
        String boundary = 'Boundary7MA4YWxkTrZu0gW';
        String CRLF     = '\r\n';

        String partHeader =
            '--' + boundary + CRLF +
            'Content-Disposition: form-data; name="File"; filename="' + fileName + '"' + CRLF +
            'Content-Type: ' + contentType + CRLF +
            CRLF;
        String closingBoundary = CRLF + '--' + boundary + '--' + CRLF;

        Blob headerBlob = Blob.valueOf(partHeader);
        Integer headerRem = Math.mod(headerBlob.size(), 3);
        if (headerRem != 0) {
            String spaces = headerRem == 1 ? '  ' : ' ';
            headerBlob = Blob.valueOf(partHeader + spaces);
        }

        Integer fileRem = Math.mod(fileBlob.size(), 3);
        String filePaddedB64;
        if (fileRem == 0) {
            filePaddedB64 = EncodingUtil.base64Encode(fileBlob);
        } else {
            String rawB64 = EncodingUtil.base64Encode(fileBlob);
            filePaddedB64 = rawB64.left(rawB64.length() - 4);
        }

        String headerB64  = EncodingUtil.base64Encode(headerBlob).removeEnd('=').removeEnd('=');
        String closingB64 = EncodingUtil.base64Encode(Blob.valueOf(closingBoundary));
        String combined   = headerB64 + filePaddedB64 + closingB64;
        while (Math.mod(combined.length(), 4) != 0) { combined += '='; }

        Blob multipartBody = EncodingUtil.base64Decode(combined);

        String token = fetchToken();
        OCR_Config__mdt config = getConfig();
        HttpRequest req = new HttpRequest();
        req.setEndpoint(config.Base_URL__c + '/digitization/start?api-version=2.0');
        req.setMethod('POST');
        req.setHeader('Authorization', 'Bearer ' + token);
        req.setHeader('Content-Type', 'multipart/form-data; boundary=' + boundary);
        req.setBodyAsBlob(multipartBody);
        req.setTimeout(60000);

        HttpResponse res = new Http().send(req);
        if (res.getStatusCode() != 202 && res.getStatusCode() != 200) {
            throw new AuraHandledException('Digitize failed (' + res.getStatusCode() + '): ' + res.getBody());
        }
        return (String)((Map<String,Object>) JSON.deserializeUntyped(res.getBody())).get('documentId');
    }

    // ─── Step 2: Digitize document (AuraEnabled) ───
   @AuraEnabled
public static String digitizeDocument(String base64Data, String contentType, String token) {
    try {
        cachedToken = token; // inject into cache
        return digitizeDocumentInternal(base64Data, contentType);
    } catch (AuraHandledException e) {
        throw e;
    } catch (Exception e) {
        throw new AuraHandledException('Digitize error: ' + e.getMessage());
    }
}

    // ─── Step 3: Poll digitization result (single poll — LWC retries) ───
   @AuraEnabled
public static Map<String, String> pollDigitizationResult(String documentId, String token) {
    try {
        cachedToken = token; // inject into cache
        OCR_Config__mdt config = getConfig();
        String resultUrl = config.Base_URL__c + '/digitization/result/' + documentId + '?api-version=2.0';

        HttpRequest req = new HttpRequest();
        req.setEndpoint(resultUrl);
        req.setMethod('GET');
        req.setHeader('Authorization', 'Bearer ' + token);
        req.setTimeout(30000);

        HttpResponse res = new Http().send(req);
        if (res.getStatusCode() != 200) {
            throw new AuraHandledException('Poll failed (' + res.getStatusCode() + '): ' + res.getBody());
        }

        Map<String,Object> body   = (Map<String,Object>) JSON.deserializeUntyped(res.getBody());
        String             status = (String) body.get('status');

        Map<String, String> result = new Map<String, String>();
        result.put('status', status);

        if (status == 'Succeeded') {
            Object docText = body.get('documentText');
            if (docText == null) {
                Map<String,Object> resultObj = (Map<String,Object>) body.get('result');
                if (resultObj != null) {
                    docText = resultObj.get('documentObjectModel');
                    if (docText == null) docText = resultObj.get('documentText');
                }
            }
            if (docText != null) {
                result.put('documentText', JSON.serialize(docText));
            } else {
                result.put('documentText', JSON.serialize(body.get('result')));
            }
        } else if (status == 'Failed') {
            Object errObj = body.get('error');
            String errMsg = errObj != null ? JSON.serialize(errObj) : res.getBody();
            throw new AuraHandledException('Digitization failed: ' + errMsg);
        }

        return result;

    } catch (AuraHandledException e) {
        throw e;
    } catch (Exception e) {
        throw new AuraHandledException('Poll error: ' + e.getMessage());
    }
}

    // ─── Step 4: Extract fields (internal) ───
    private static Map<String, String> extractFieldsInternal(String documentId, String documentTextJson) {
        String token = fetchToken();
        String body = JSON.serialize(new Map<String, Object>{
            'documentId'   => documentId,
            'documentText' => JSON.deserializeUntyped(documentTextJson),
            'prompts' => new List<Map<String,Object>>{
    new Map<String,Object>{ 'id' => 'total_amount',    'question' => 'Grand total as number only, no currency symbol.' },
    new Map<String,Object>{ 'id' => 'invoice_date',    'question' => 'Invoice or bill date. Return DD/MM/YYYY.' },
    new Map<String,Object>{ 'id' => 'from_date',       'question' => 'From date, start date, check-in or journey date. Return DD/MM/YYYY.' },
    new Map<String,Object>{ 'id' => 'to_date',         'question' => 'To date, end date or check-out date. Return DD/MM/YYYY.' },
    new Map<String,Object>{ 'id' => 'vendor_gstin',    'question' => '15-character GSTIN of seller. Return alphanumeric code only.' },
    new Map<String,Object>{ 'id' => 'tax_rate',        'question' => 'GST percentage number only. Look for IGST, CGST, SGST.' },
    new Map<String,Object>{ 'id' => 'currency',        'question' => 'Currency used. Return INR or USD only.' },
    new Map<String,Object>{ 'id' => 'billing_address', 'question' => 'Buyer full address with city, state, pincode.' },
    new Map<String,Object>{ 'id' => 'description',     'question' => 'Main items or services in one line. E.g. Hotel stay 2 nights, Flight Mumbai to Delhi.' }
}
        });

        HttpRequest req = new HttpRequest();
        req.setEndpoint(getConfig().Base_URL__c + '/extractors/generative_extractor/extraction?api-version=2.0');
        req.setMethod('POST');
        req.setHeader('Authorization', 'Bearer ' + token);
        req.setHeader('Content-Type', 'application/json');
        req.setBody(body);
        req.setTimeout(120000);

        HttpResponse res = new Http().send(req);
        if (res.getStatusCode() != 200) {
            throw new AuraHandledException('Extract failed (' + res.getStatusCode() + '): ' + res.getBody());
        }
        return parseExtractionResult(res.getBody(), documentTextJson);
    }

    // ─── Step 4: Extract fields (AuraEnabled) ───
    @AuraEnabled
public static Map<String, String> extractFields(String documentId, String documentTextJson, String token) {
    try {
        cachedToken = token; // inject into cache
        return extractFieldsInternal(documentId, documentTextJson);
    } catch (AuraHandledException e) {
        throw e;
    } catch (Exception e) {
        throw new AuraHandledException('Extract error: ' + e.getMessage());
    }
}

    // ─── Parse extraction response ───
    private static Map<String, String> parseExtractionResult(String responseBody, String rawDocumentText) {
        Map<String, String> result = new Map<String, String>{
            'amount' => '', 'date' => '', 'toDate' => '', 'gstin' => '', 'taxCode' => '',
            'currency' => '', 'description' => '', 'location' => ''
        };
        try {
            if (!String.isBlank(rawDocumentText)) {
                String rawUpper = rawDocumentText.toUpperCase();
                if      (rawUpper.contains('USD') || rawUpper.contains('US DOLLAR')) result.put('currency', 'US Dollar');
                else if (rawUpper.contains('₹') || rawUpper.contains('INR') || rawUpper.contains(' RS ') || rawUpper.contains('RS.') || rawUpper.contains('RUPEE')) result.put('currency', 'Indian Rupee');
                else if (rawUpper.contains('$')) result.put('currency', 'US Dollar');
            }

            Map<String,Object> root             = (Map<String,Object>) JSON.deserializeUntyped(responseBody);
            Map<String,Object> extractionResult = (Map<String,Object>) root.get('extractionResult');
            if (extractionResult == null) return result;
            Map<String,Object> resultsDoc = (Map<String,Object>) extractionResult.get('Results');
            if (resultsDoc == null) resultsDoc = (Map<String,Object>) extractionResult.get('ResultsDocument');
            if (resultsDoc == null) return result;
            List<Object> fields = (List<Object>) resultsDoc.get('Fields');
            if (fields == null) fields = (List<Object>) resultsDoc.get('fields');
            if (fields == null) return result;

            Map<String, String> extracted = new Map<String, String>();
            for (Object fieldObj : fields) {
                Map<String,Object> field  = (Map<String,Object>) fieldObj;
                String             fId    = (String) field.get('FieldId');
                if (String.isBlank(fId))  fId = (String) field.get('FieldName');
                if (fId != null && fId.contains('.')) fId = fId.substringAfterLast('.');
                List<Object>       values = (List<Object>) field.get('Values');
                if (values == null || values.isEmpty()) continue;
                Object vObj = ((Map<String,Object>) values[0]).get('Value');
                String val  = vObj != null ? String.valueOf(vObj).trim() : '';
                if (String.isBlank(val) || val == 'null') continue;
                extracted.put(fId, val);
            }

            if (extracted.containsKey('total_amount'))    result.put('amount',  extracted.get('total_amount').replaceAll('[^0-9.]', ''));
            if (extracted.containsKey('from_date'))       result.put('date',    formatDate(extracted.get('from_date')));
            if (extracted.containsKey('to_date'))         result.put('toDate',  formatDate(extracted.get('to_date')));
            if (extracted.containsKey('invoice_date') && String.isBlank(result.get('date')))
                                                          result.put('date',    formatDate(extracted.get('invoice_date')));
            if (extracted.containsKey('vendor_gstin'))    result.put('gstin',   extracted.get('vendor_gstin').replaceAll('[^A-Z0-9a-z]', '').toUpperCase());
            if (extracted.containsKey('tax_rate'))        { String tc = mapTaxCode(extracted.get('tax_rate')); if (!String.isBlank(tc)) result.put('taxCode', tc); }
            if (extracted.containsKey('currency'))        result.put('currency', mapCurrency(extracted.get('currency')));
            if (extracted.containsKey('billing_address')) result.put('location', extracted.get('billing_address'));
            if (extracted.containsKey('description')) {
                String descVal = extracted.get('description');
                result.put('description', descVal.length() > 255 ? descVal.left(255) : descVal);
            }

            if (String.isBlank(result.get('currency'))) result.put('currency', 'Indian Rupee');

        } catch (Exception e) {
            System.debug('=== PARSE ERROR: ' + e.getMessage() + ' | ' + e.getStackTraceString());
        }

        return result;
    }

    private static String formatDate(String rawDate) {
        if (String.isBlank(rawDate)) return '';
        try {
            String d = rawDate.trim().split('T')[0].trim();
            Map<String,String> monthMap = new Map<String,String>{
                'jan'=>'01','feb'=>'02','mar'=>'03','apr'=>'04',
                'may'=>'05','jun'=>'06','jul'=>'07','aug'=>'08',
                'sep'=>'09','oct'=>'10','nov'=>'11','dec'=>'12'
            };
            String dLower = d.toLowerCase();
            for (String mon : monthMap.keySet()) {
                if (dLower.contains(mon)) {
                    d = d.replaceAll('(?i)' + mon, monthMap.get(mon));
                    break;
                }
            }
            d = d.replaceAll('[^0-9/\\-]', '').trim();
            if (String.isBlank(d)) return '';
            if (d.contains('/')) {
                List<String> parts = d.split('/');
                if (parts.size() == 3 && parts[0].length() <= 2) {
                    String year = parts[2].length() == 2 ? '20' + parts[2] : parts[2];
                    return year + '-' + parts[1].leftPad(2, '0') + '-' + parts[0].leftPad(2, '0');
                }
            }
            if (d.contains('-')) {
                List<String> parts = d.split('-');
                if (parts.size() == 3) {
                    if (parts[0].length() == 4) return d;
                    String year = parts[2].length() == 2 ? '20' + parts[2] : parts[2];
                    return year + '-' + parts[1].leftPad(2, '0') + '-' + parts[0].leftPad(2, '0');
                }
            }
            return d;
        } catch (Exception e) { return ''; }
    }

    @AuraEnabled
    public static Map<String, String> getToken() {
    try {
        OCR_Config__mdt config = getConfig();
        HttpRequest req = new HttpRequest();
        req.setEndpoint(config.Token_URL__c);
        req.setMethod('POST');
        req.setHeader('Content-Type', 'application/x-www-form-urlencoded');
        req.setBody(
            'grant_type=client_credentials' +
            '&client_id='     + EncodingUtil.urlEncode(config.App_Id__c,     'UTF-8') +
            '&client_secret=' + EncodingUtil.urlEncode(config.App_Secret__c, 'UTF-8') +
            '&scope=Du.Digitization.Api%20Du.Extraction.Api'
        );
        req.setTimeout(30000);
        HttpResponse res = new Http().send(req);
        if (res.getStatusCode() != 200) {
            throw new AuraHandledException('Token failed (' + res.getStatusCode() + '): ' + res.getBody());
        }
        Map<String,Object> body = (Map<String,Object>) JSON.deserializeUntyped(res.getBody());
        String token = (String) body.get('access_token');
        
        // Get expiry (usually 3600 seconds)
        Object expiresIn = body.get('expires_in');
        String expiry = expiresIn != null ? String.valueOf(expiresIn) : '3600';
        
        return new Map<String, String>{
            'token'     => token,
            'expiresIn' => expiry
        };
    } catch (AuraHandledException e) {
        throw e;
    } catch (Exception e) {
        throw new AuraHandledException('Token error: ' + e.getMessage());
    }
}

    // ── Get or Refresh Token (uses Custom Setting cache) ──
    @AuraEnabled
    public static String getOrRefreshToken() {
        try {
            UiPath_Token__c setting = UiPath_Token__c.getInstance();
            if (setting != null &&
                !String.isBlank(setting.Token__c) &&
                setting.Token_Expiry__c != null &&
                setting.Token_Expiry__c > DateTime.now().addMinutes(2)) {
                System.debug('Using cached UiPath token from Custom Setting');
                String cached = (setting.Token__c       != null ? setting.Token__c       : '') +
                                (setting.Token_Part_2__c != null ? setting.Token_Part_2__c : '') +
                                (setting.Token_Part_3__c != null ? setting.Token_Part_3__c : '') +
                                (setting.Token_Part_4__c != null ? setting.Token_Part_4__c : '');
                return cached;
            }

            System.debug('Fetching new UiPath token');
            OCR_Config__mdt config = getConfig();
            HttpRequest req = new HttpRequest();
            req.setEndpoint(config.Token_URL__c);
            req.setMethod('POST');
            req.setHeader('Content-Type', 'application/x-www-form-urlencoded');
            req.setBody(
                'grant_type=client_credentials' +
                '&client_id='     + EncodingUtil.urlEncode(config.App_Id__c,     'UTF-8') +
                '&client_secret=' + EncodingUtil.urlEncode(config.App_Secret__c, 'UTF-8') +
                '&scope=Du.Digitization.Api%20Du.Extraction.Api'
            );
            req.setTimeout(30000);
            HttpResponse res = new Http().send(req);
            if (res.getStatusCode() != 200) {
                throw new AuraHandledException('Token failed (' + res.getStatusCode() + '): ' + res.getBody());
            }

            Map<String,Object> body     = (Map<String,Object>) JSON.deserializeUntyped(res.getBody());
            String             newToken = (String) body.get('access_token');
            Integer            expSecs  = body.get('expires_in') != null ? Integer.valueOf(String.valueOf(body.get('expires_in'))) : 3600;
            DateTime           expiry   = DateTime.now().addSeconds(expSecs);

            // Split token into 255-char chunks
            if (setting == null) setting = new UiPath_Token__c();
            setting.Token__c        = newToken.length() > 255  ? newToken.substring(0,   255) : newToken;
            setting.Token_Part_2__c = newToken.length() > 255  ? (newToken.length() > 510  ? newToken.substring(255, 510)  : newToken.substring(255))  : '';
            setting.Token_Part_3__c = newToken.length() > 510  ? (newToken.length() > 765  ? newToken.substring(510, 765)  : newToken.substring(510))  : '';
            setting.Token_Part_4__c = newToken.length() > 765  ? (newToken.length() > 1020 ? newToken.substring(765, 1020) : newToken.substring(765))  : '';
            setting.Token_Expiry__c = expiry;
            upsert setting;

            System.debug('New UiPath token saved, expires: ' + expiry);
            return newToken;

        } catch (AuraHandledException e) {
            throw e;
        } catch (Exception e) {
            throw new AuraHandledException('getOrRefreshToken error: ' + e.getMessage());
        }
    }

    // ── Currency Mapping ──
    private static String mapCurrency(String uipathValue) {
        if (String.isBlank(uipathValue)) return 'Indian Rupee';
        String v = uipathValue.toUpperCase().trim();
        if (v == 'INR' || v == 'RS' || v == 'RS.' || v == '\u20b9' ||
            v.contains('RUPEE') || v.contains('INDIAN RUPEE'))
            return 'Indian Rupee';
        if (v == 'USD' || v == '$' || v.contains('US DOLLAR'))
            return 'US Dollar';
        return 'Indian Rupee';
    }

    // ── Tax Code Mapping ──
    private static String mapTaxCode(String uipathValue) {
        if (String.isBlank(uipathValue)) return '';
        String v = uipathValue.toUpperCase().trim();
        if (v == '5' || v == '5.0')   return 'G6 - GST IGST 5%';
        if (v == '18' || v == '18.0') return 'G1 - GST IGST 18%';
        Pattern pct = Pattern.compile('(\\d+)\\s*%');
        Matcher m   = pct.matcher(v);
        if (m.find()) {
            Integer rate = Integer.valueOf(m.group(1));
            return rate == 5 ? 'G6 - GST IGST 5%' : 'G1 - GST IGST 18%';
        }
        if (v.contains('GST') || v.contains('IGST') || v.contains('CGST') || v.contains('SGST'))
            return 'G1 - GST IGST 18%';
        return '';
    }

}
