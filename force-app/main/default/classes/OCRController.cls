public with sharing class OCRController {

    private static final String TOKEN_URL    = 'https://cloud.uipath.com/identity_/connect/token';
    private static final String BASE_URL     = 'https://cloud.uipath.com/926b65c0-d884-4a83-96ca-f1926b0004a8/a313664e-d6d6-44d0-90e9-e249760b8a47/du_/api/framework/projects/00000000-0000-0000-0000-000000000001';

    // ─── List available extractors (temporary — use to find correct extractor ID) ───
    @AuraEnabled
    public static String getExtractors(String token) {
        HttpRequest req = new HttpRequest();
        req.setEndpoint(BASE_URL + '/extractors?api-version=2.0');
        req.setMethod('GET');
        req.setHeader('Authorization', 'Bearer ' + token);
        req.setTimeout(30000);
        HttpResponse res = new Http().send(req);
        System.debug('=== EXTRACTORS status: ' + res.getStatusCode());
        System.debug('=== EXTRACTORS body: ' + res.getBody());
        return res.getBody();
    }

    // ─── Step 1: Get Token ───
    @AuraEnabled
    public static String getOCRToken() {
        String step = 'GET_TOKEN';
        try {
            System.debug('=== OCR GET_TOKEN START ===');
            OCR_Config__mdt config = [
                SELECT App_Id__c, App_Secret__c
                FROM OCR_Config__mdt
                WHERE DeveloperName = 'OCR_Config'
                LIMIT 1
            ];
            System.debug('Config loaded. App_Id length: ' + config.App_Id__c.length());

            HttpRequest req = new HttpRequest();
            req.setEndpoint(TOKEN_URL);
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
            System.debug('Token response status: ' + res.getStatusCode());
            writeLog(step, res.getStatusCode(), res.getBody().left(200), null);

            if (res.getStatusCode() != 200) {
                throw new AuraHandledException('Token failed (' + res.getStatusCode() + '): ' + res.getBody());
            }
            String token = (String)((Map<String,Object>)JSON.deserializeUntyped(res.getBody())).get('access_token');
            System.debug('Token obtained. Length: ' + token.length());
            return token;

        } catch (AuraHandledException e) {
            throw e;
        } catch (Exception e) {
            System.debug('Exception in GET_TOKEN: ' + e.getMessage());
            writeLog(step, 0, e.getMessage(), null);
            throw new AuraHandledException('Token error: ' + e.getMessage());
        }
    }

    // ─── Step 2: Digitize document ───
    @AuraEnabled
    public static String digitizeDocument(String base64Data, String contentType, String token) {
        String step = 'DIGITIZE';
        try {
            if (String.isBlank(base64Data)) throw new AuraHandledException('base64Data is empty');
            if (String.isBlank(token))      throw new AuraHandledException('token is empty');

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

            // Pad header blob to multiple of 3 bytes for clean base64 boundary
            Blob   headerBlob  = Blob.valueOf(partHeader);
            Integer headerRem  = Math.mod(headerBlob.size(), 3);
            if (headerRem != 0) {
                String spaces = headerRem == 1 ? '  ' : ' ';
                headerBlob = Blob.valueOf(partHeader + spaces);
            }

            // Pad file blob to multiple of 3 bytes
            Integer fileRem = Math.mod(fileBlob.size(), 3);
            String  filePaddedB64;
            if (fileRem == 0) {
                filePaddedB64 = EncodingUtil.base64Encode(fileBlob);
            } else {
                Integer extraBytes = 3 - fileRem;
                String  rawB64     = EncodingUtil.base64Encode(fileBlob);
                Integer charsToRemove = extraBytes == 1 ? 4 : 4;
                filePaddedB64 = rawB64.left(rawB64.length() - charsToRemove);
            }

            String headerB64  = EncodingUtil.base64Encode(headerBlob);
            String closingB64 = EncodingUtil.base64Encode(Blob.valueOf(closingBoundary));

            // Strip padding from header (3-byte aligned so no padding expected)
            headerB64 = headerB64.removeEnd('=').removeEnd('=');

            String combined = headerB64 + filePaddedB64 + closingB64;

            // Ensure valid base64 length
            while (Math.mod(combined.length(), 4) != 0) { combined += '='; }

            Blob multipartBody = EncodingUtil.base64Decode(combined);

            System.debug('=== headerBlob size: ' + headerBlob.size());
            System.debug('=== fileBlob size: ' + fileBlob.size());
            System.debug('=== multipartBody size: ' + multipartBody.size());
            System.debug('=== header b64 length: ' + headerB64.length());
            System.debug('=== file b64 length: ' + cleanBase64.length());

            HttpRequest req = new HttpRequest();
            req.setEndpoint(BASE_URL + '/digitization/start?api-version=2.0');  //API which we are using
            req.setMethod('POST');
            req.setHeader('Authorization', 'Bearer ' + token);
            req.setHeader('Content-Type', 'multipart/form-data; boundary=' + boundary);
            req.setBodyAsBlob(multipartBody);
            req.setTimeout(60000);

            HttpResponse res = new Http().send(req);
            System.debug('=== DIGITIZE status: ' + res.getStatusCode());
            System.debug('=== DIGITIZE body: ' + res.getBody());
            writeLog(step, res.getStatusCode(), res.getBody().left(2000), null);

            if (res.getStatusCode() != 202 && res.getStatusCode() != 200) {
                throw new AuraHandledException('Digitize failed (' + res.getStatusCode() + '): ' + res.getBody());
            }

            Map<String,Object> result = (Map<String,Object>) JSON.deserializeUntyped(res.getBody());
            return (String) result.get('documentId');

        } catch (AuraHandledException e) {
            throw e;
        } catch (Exception e) {
            writeLog(step, 0, e.getMessage() + ' | ' + e.getStackTraceString(), null);
            throw new AuraHandledException('Digitize error: ' + e.getMessage());
        }
    }

    // ─── Step 3: Poll digitization result (single poll — LWC retries) ───
    @AuraEnabled
    public static Map<String, String> pollDigitizationResult(String documentId, String token) {
        String step = 'POLL_DIGITIZE';
        try {
            String resultUrl = BASE_URL + '/digitization/result/' + documentId + '?api-version=2.0';

            HttpRequest req = new HttpRequest();
            req.setEndpoint(resultUrl);
            req.setMethod('GET');
            req.setHeader('Authorization', 'Bearer ' + token);
            req.setTimeout(30000);

            HttpResponse res = new Http().send(req);
            System.debug('=== POLL status: ' + res.getStatusCode());
            System.debug('=== POLL body: ' + res.getBody());
            writeLog(step, res.getStatusCode(), res.getBody().left(3000), documentId);

            if (res.getStatusCode() != 200) {
                throw new AuraHandledException('Poll failed (' + res.getStatusCode() + '): ' + res.getBody());
            }

            Map<String,Object> body   = (Map<String,Object>) JSON.deserializeUntyped(res.getBody());
            String             status = (String) body.get('status');

            Map<String, String> result = new Map<String, String>();
            result.put('status', status);

            if (status == 'Succeeded') {
                // Response structure: { status, result: { documentObjectModel: {...} } }
                // OR: { status, documentText: {...} } depending on API version
                Object docText = body.get('documentText');
                if (docText == null) {
                    Map<String,Object> resultObj = (Map<String,Object>) body.get('result');
                    if (resultObj != null) {
                        docText = resultObj.get('documentObjectModel');
                        if (docText == null) docText = resultObj.get('documentText');
                    }
                }
                System.debug('=== docText found: ' + (docText != null));
                if (docText != null) {
                    result.put('documentText', JSON.serialize(docText));
                } else {
                    // Pass full result body so extraction step can try
                    result.put('documentText', JSON.serialize(body.get('result')));
                }
            } else if (status == 'Failed') {
                // Log full error for debugging
                Object errObj = body.get('error');
                String errMsg = errObj != null ? JSON.serialize(errObj) : res.getBody();
                System.debug('=== POLL FAILED error: ' + errMsg);
                writeLog(step + '_FAILED', 0, errMsg, documentId);
                throw new AuraHandledException('Digitization failed: ' + errMsg);
            }

            return result;

        } catch (AuraHandledException e) {
            throw e;
        } catch (Exception e) {
            writeLog(step, 0, e.getMessage(), documentId);
            throw new AuraHandledException('Poll error: ' + e.getMessage());
        }
    }

    // ─── Step 4: Extract fields ───
    @AuraEnabled
    public static Map<String, String> extractFields(String documentId, String documentTextJson, String token) {
        String step = 'EXTRACT';
        try {
            // Generative extractor requires prompts with id + question
            String body = JSON.serialize(new Map<String, Object>{
                'documentId'   => documentId,
                'documentText' => JSON.deserializeUntyped(documentTextJson),
                'prompts'      => new List<Map<String,Object>>{
                    new Map<String,Object>{ 'id' => 'total_amount',    'question' => 'What is the total amount or grand total? Look for Amount, Total, Grand Total, Bill Amount, Net Amount, Fare. Return only the number without currency symbol.' },
                    new Map<String,Object>{ 'id' => 'invoice_date',    'question' => 'What is the date of this invoice, bill or receipt? Look for Invoice Date, Bill Date, Date, Transaction Date.' },
                    new Map<String,Object>{ 'id' => 'from_date',       'question' => 'What is the from date, start date, travel date or check-in date? Look for From Date, Start Date, Travel Date, Journey Date, Check-in.' },
                    new Map<String,Object>{ 'id' => 'to_date',         'question' => 'What is the to date, end date, return date or check-out date? Look for To Date, End Date, Return Date, Check-out.' },
                    new Map<String,Object>{ 'id' => 'vendor_gstin',    'question' => 'What is the GST Identification Number of the seller or vendor? It is a 15 character alphanumeric code. Look for GSTIN, GST No, GST Number.' },
                    new Map<String,Object>{ 'id' => 'tax_rate',        'question' => 'What is the GST tax percentage applied? Look for GST%, IGST%, CGST%, SGST%, Tax Rate, Tax %.' },
                    new Map<String,Object>{ 'id' => 'currency',        'question' => 'What is the currency used in this bill? Look for Rs, INR or ₹ for Indian Rupee, $ or USD for US Dollar.' },
                    new Map<String,Object>{ 'id' => 'vendor_name',     'question' => 'What is the name of the seller, vendor, supplier or merchant issuing this bill?' },
                    new Map<String,Object>{ 'id' => 'vendor_address',  'question' => 'What is the full address of the seller or vendor including city, state and pincode?' },
                    new Map<String,Object>{ 'id' => 'billing_address', 'question' => 'What is the full address of the buyer or customer including city, state and pincode?' },
                    new Map<String,Object>{ 'id' => 'description',     'question' => 'ist the main items, services or goods mentioned in this bill. Include product names, service types, or purpose of expense. Be specific and concise in one line. For example: Hotel stay 2 nights, Flight Mumbai to Delhi, Cab service local conveyance, Food and meals, Pump installation and logistics.' }
                }
            });

            System.debug('=== EXTRACT request body: ' + body);

            HttpRequest req = new HttpRequest();
            req.setEndpoint(BASE_URL + '/extractors/generative_extractor/extraction?api-version=2.0');
            req.setMethod('POST');
            req.setHeader('Authorization', 'Bearer ' + token);
            req.setHeader('Content-Type', 'application/json');
            req.setBody(body);
            req.setTimeout(120000);

            HttpResponse res = new Http().send(req);
            System.debug('=== EXTRACT status: ' + res.getStatusCode());
            System.debug('=== EXTRACT body: ' + res.getBody().left(3000));
            writeLog(step, res.getStatusCode(), res.getBody().left(3000), documentId);

            if (res.getStatusCode() != 200) {
                throw new AuraHandledException('Extract failed (' + res.getStatusCode() + '): ' + res.getBody());
            }

            return parseExtractionResult(res.getBody(), documentTextJson);

        } catch (AuraHandledException e) {
            throw e;
        } catch (Exception e) {
            writeLog(step, 0, e.getMessage(), documentId);
            throw new AuraHandledException('Extract error: ' + e.getMessage());
        }
    }

    // ─── Parse extraction response ───
    private static Map<String, String> parseExtractionResult(String responseBody, String rawDocumentText) {
        Map<String, String> result = new Map<String, String>{
            'amount' => '', 'date' => '', 'toDate' => '', 'gstin' => '', 'taxCode' => '',
            'currency' => '', 'description' => '', 'location' => '',
            'expenseType' => '', 'regionCode' => ''
        };
        try {
            // ── Detect currency from raw OCR text ──
            if (!String.isBlank(rawDocumentText)) {
                String rawUpper = rawDocumentText.toUpperCase();
                if      (rawUpper.contains('USD') || rawUpper.contains('US DOLLAR')) result.put('currency', 'US Dollar');
                else if (rawUpper.contains('₹') || rawUpper.contains('INR') || rawUpper.contains(' RS ') || rawUpper.contains('RS.') || rawUpper.contains('RUPEE')) result.put('currency', 'Indian Rupee');
                else if (rawUpper.contains('$')) result.put('currency', 'US Dollar');
            }

            Map<String,Object> root             = (Map<String,Object>) JSON.deserializeUntyped(responseBody);
            Map<String,Object> extractionResult = (Map<String,Object>) root.get('extractionResult');
            if (extractionResult == null) return result;
            // Generative extractor v2.0 uses 'Results', older used 'ResultsDocument'
            Map<String,Object> resultsDoc = (Map<String,Object>) extractionResult.get('Results');
            if (resultsDoc == null) resultsDoc = (Map<String,Object>) extractionResult.get('ResultsDocument');
            if (resultsDoc == null) return result;
            List<Object> fields = (List<Object>) resultsDoc.get('Fields');
            if (fields == null) fields = (List<Object>) resultsDoc.get('fields');
            if (fields == null) return result;

            // Build map of promptId -> value
            Map<String, String> extracted = new Map<String, String>();
            for (Object fieldObj : fields) {
                Map<String,Object> field  = (Map<String,Object>) fieldObj;
                // Generative extractor uses FieldId matching our prompt id — strip 'Unknown.' prefix
                String             fId    = (String) field.get('FieldId');
                if (String.isBlank(fId))  fId = (String) field.get('FieldName');
                if (fId != null && fId.contains('.')) fId = fId.substringAfterLast('.');
                List<Object>       values = (List<Object>) field.get('Values');
                if (values == null || values.isEmpty()) continue;
                Object vObj = ((Map<String,Object>) values[0]).get('Value');
                String val  = vObj != null ? String.valueOf(vObj).trim() : '';
                if (String.isBlank(val) || val == 'null') continue;
                System.debug('=== PROMPT: ' + fId + ' = ' + val);
                extracted.put(fId, val);
            }

            // Map prompt ids to result fields
            if (extracted.containsKey('total_amount'))    result.put('amount',   extracted.get('total_amount').replaceAll('[^0-9.]', ''));
            if (extracted.containsKey('from_date'))        {
                System.debug('=== RAW FROM_DATE: ' + extracted.get('from_date'));
                result.put('date',   formatDate(extracted.get('from_date')));
                System.debug('=== FORMATTED FROM_DATE: ' + result.get('date'));
            }
            if (extracted.containsKey('to_date'))          {
                System.debug('=== RAW TO_DATE: ' + extracted.get('to_date'));
                result.put('toDate', formatDate(extracted.get('to_date')));
            }
            if (extracted.containsKey('invoice_date') && String.isBlank(result.get('date'))) {
                System.debug('=== RAW DATE VALUE: ' + extracted.get('invoice_date'));
                result.put('date', formatDate(extracted.get('invoice_date')));
                System.debug('=== FORMATTED DATE: ' + result.get('date'));
            }
            if (extracted.containsKey('vendor_gstin'))    result.put('gstin',    extracted.get('vendor_gstin').replaceAll('[^A-Z0-9a-z]', '').toUpperCase());
            if (extracted.containsKey('tax_rate'))        { String tc = mapTaxCode(extracted.get('tax_rate')); if (!String.isBlank(tc)) result.put('taxCode', tc); }
            if (extracted.containsKey('currency'))        result.put('currency', mapCurrency(extracted.get('currency')));
            if (extracted.containsKey('billing_address')) {
                result.put('location', extracted.get('billing_address'));
                String p = mapRegionFromPincode(extracted.get('billing_address'));
                if (!String.isBlank(p)) result.put('regionCode', p);
            } else if (extracted.containsKey('vendor_address')) {
                result.put('location', extracted.get('vendor_address'));
                String p = mapRegionFromPincode(extracted.get('vendor_address'));
                if (!String.isBlank(p)) result.put('regionCode', p);
            }
            if (extracted.containsKey('description'))  result.put('description', extracted.get('description'));
            else if (extracted.containsKey('vendor_name')) result.put('description', 'Bill from ' + extracted.get('vendor_name'));

            if (String.isBlank(result.get('currency'))) result.put('currency', 'Indian Rupee');

            System.debug('=== EXTRACTED KEYS: ' + extracted.keySet());

        } catch (Exception e) {
            System.debug('=== PARSE ERROR: ' + e.getMessage() + ' | ' + e.getStackTraceString());
        }

        System.debug('=== MAPPED: amount=' + result.get('amount') + ' date=' + result.get('date') + ' gstin=' + result.get('gstin') + ' taxCode=' + result.get('taxCode') + ' currency=' + result.get('currency') + ' location=' + result.get('location') + ' description=' + result.get('description'));
        return result;
    }

    private static String formatDate(String rawDate) {
    if (String.isBlank(rawDate)) return '';
    try {
        String d = rawDate.trim().split('T')[0].trim();

        // Handle month name formats e.g. "10-Apr-2026" or "10 Apr 26"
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

        // Clean non-date chars
        d = d.replaceAll('[^0-9/\\-]', '').trim();
        if (String.isBlank(d)) return '';

        if (d.contains('/')) {
            List<String> parts = d.split('/');
            if (parts.size() == 3 && parts[0].length() <= 2) {
                String year  = parts[2].length() == 2 ? '20' + parts[2] : parts[2];
                return year + '-' + parts[1].leftPad(2, '0') + '-' + parts[0].leftPad(2, '0');
            }
        }
        if (d.contains('-')) {
            List<String> parts = d.split('-');
            if (parts.size() == 3) {
                if (parts[0].length() == 4) return d; // already YYYY-MM-DD
                String year  = parts[2].length() == 2 ? '20' + parts[2] : parts[2];
                return year + '-' + parts[1].leftPad(2, '0') + '-' + parts[0].leftPad(2, '0');
            }
        }
        return d;
    } catch (Exception e) { return ''; }
}

    // ── Expense Type Mapping ──
private static String mapExpenseType(String uipathValue) {
    if (String.isBlank(uipathValue)) return '';
    String v = uipathValue.toLowerCase();
    if (v.contains('flight') || v.contains('airline') || v.contains('air fare') || v.contains('airfare'))
        return 'Flight';
    if (v.contains('hotel') || v.contains('lodge') || v.contains('lodging') || v.contains('boarding') ||
        v.contains('accommodation') || v.contains('room') || v.contains('stay'))
        return 'Stay';
    if (v.contains('food') || v.contains('meal') || v.contains('restaurant') ||
        v.contains('dining') || v.contains('cafe') || v.contains('canteen'))
        return 'Food';
    if (v.contains('travel') || v.contains('train') || v.contains('bus') || v.contains('taxi') ||
        v.contains('cab') || v.contains('uber') || v.contains('transport') || v.contains('rail'))
        return 'Travel';
    return 'Others';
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

    // 1. Exact number — UiPath returns just "5" or "18"
    if (v == '5' || v == '5.0')   return 'G6 - GST IGST 5%';
    if (v == '18' || v == '18.0') return 'G1 - GST IGST 18%';

    // 2. Regex — extract first number before % e.g. "18%", "Tax Amount (18%): $6,715", "IGST @5%"
    Pattern pct = Pattern.compile('(\\d+)\\s*%');
    Matcher m   = pct.matcher(v);
    if (m.find()) {
        Integer rate = Integer.valueOf(m.group(1));
        return rate == 5 ? 'G6 - GST IGST 5%' : 'G1 - GST IGST 18%';
    }

    // 3. No % found — only return a value if there is a GST keyword, else return blank
    if (v.contains('GST') || v.contains('IGST') || v.contains('CGST') || v.contains('SGST'))
        return 'G1 - GST IGST 18%';

    // 4. Pure number with no % — could be an amount, do NOT default
    return '';
}
// ── Region from Pincode ──
private static String mapRegionFromPincode(String uipathValue) {
    if (String.isBlank(uipathValue)) return '';
    // Extract 6-digit pincode from address string
    Pattern p = Pattern.compile('\\b[1-9][0-9]{5}\\b');
    Matcher m = p.matcher(uipathValue);
    if (m.find()) return m.group();
    return '';
}

    // ─── Write log to OCR_Log__c ───
    private static void writeLog(String step, Integer statusCode, String response, String documentId) {
        try {
            OCR_Log__c log = new OCR_Log__c(
                Step__c        = step,
                Status_Code__c = statusCode,
                Response__c    = response,
                Document_Id__c = documentId,
                Logged_At__c   = DateTime.now()
            );
            insert log;
        } catch (Exception e) {
            // Never let logging break the main flow
        }
    }
}
