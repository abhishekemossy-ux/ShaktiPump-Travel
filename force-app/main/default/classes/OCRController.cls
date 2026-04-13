public with sharing class OCRController {

    private static final String TOKEN_URL    = 'https://cloud.uipath.com/identity_/connect/token';
    private static final String BASE_URL     = 'https://cloud.uipath.com/926b65c0-d884-4a83-96ca-f1926b0004a8/a313664e-d6d6-44d0-90e9-e249760b8a47/du_/api/framework/projects/00000000-0000-0000-0000-000000000000';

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
            req.setEndpoint(BASE_URL + '/digitization/start?api-version=1.0');  //API which we are using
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
            String resultUrl = BASE_URL + '/digitization/result/' + documentId + '?api-version=1.0';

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
            Object docTextObj = JSON.deserializeUntyped(documentTextJson);

            String body = JSON.serialize(new Map<String, Object>{
                'documentId'   => documentId,
                'documentText' => docTextObj
            });

            System.debug('=== EXTRACT request body length: ' + body.length());

            HttpRequest req = new HttpRequest();
            req.setEndpoint(BASE_URL + '/extractors/invoices_india/extraction?api-version=1.0');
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
            'amount' => '', 'date' => '', 'gstin' => '', 'taxCode' => '',
            'currency' => '', 'description' => '', 'location' => '',
            'expenseType' => '', 'regionCode' => ''
        };
        try {
            // ── Detect currency from raw OCR text — before UiPath strips symbols ──
            if (!String.isBlank(rawDocumentText)) {
                String rawUpper = rawDocumentText.toUpperCase();
                if (rawUpper.contains('USD') || rawUpper.contains('US DOLLAR'))
                    result.put('currency', 'US Dollar');
                else if (rawUpper.contains('\u20b9') || rawUpper.contains('INR') ||
                         rawUpper.contains(' RS ') || rawUpper.contains('RS.') ||
                         rawUpper.contains('RUPEE'))
                    result.put('currency', 'Indian Rupee');
                else if (rawUpper.contains('$'))
                    result.put('currency', 'US Dollar');
            }
            Map<String,Object> root             = (Map<String,Object>) JSON.deserializeUntyped(responseBody);
            Map<String,Object> extractionResult = (Map<String,Object>) root.get('extractionResult');
            if (extractionResult == null) return result;

            Map<String,Object> resultsDoc = (Map<String,Object>) extractionResult.get('ResultsDocument');
            if (resultsDoc == null) return result;

            List<Object> fields = (List<Object>) resultsDoc.get('Fields');
            System.debug('╔══ UIPATH RAW FIELDS (' + fields.size() + ' total) ══╗');
for (Object fieldObj : fields) {
    Map<String,Object> f     = (Map<String,Object>) fieldObj;
    String             fName = (String) f.get('FieldName');
    List<Object>       vals  = (List<Object>) f.get('Values');
    String             val   = '';
    if (vals != null && !vals.isEmpty()) {
        Object vObj = ((Map<String,Object>) vals[0]).get('Value');
        val = vObj != null ? String.valueOf(vObj) : 'null';
    }
    System.debug('║ RAW >> ' + fName + ' = ' + val);
}
System.debug('╚══════════════════════════════════════╝');
            if (fields == null) return result;

            for (Object fieldObj : fields) {
                Map<String,Object> field     = (Map<String,Object>) fieldObj;
                String             fieldName = (String) field.get('FieldName');
                List<Object>       values    = (List<Object>) field.get('Values');
                if (values == null || values.isEmpty()) continue;

                Map<String,Object> firstVal = (Map<String,Object>) values[0];
                Object             valueObj = firstVal.get('Value');
                String             value    = valueObj != null ? String.valueOf(valueObj) : '';
                if (String.isBlank(value) || value == 'null') continue;

                System.debug('=== FIELD: ' + fieldName + ' = ' + value);

                // ── Match by keyword in field NAME (handles any UiPath template variation) ──
                String fn = fieldName.toLowerCase();

                // ── GSTIN ──
                if (fn.contains('gstin') || fn.contains('gst number') || fn.contains('gst no') ||
                    fn.contains('tax number') || fn.contains('tax id') || fn.contains('vat number')) {
                    if (String.isBlank(result.get('gstin'))) result.put('gstin', value.replaceAll('[^A-Z0-9a-z]', '').toUpperCase());

                // ── Amount — prefer net/base amount over grand total ──
                } else if (fn.contains('net amount') || fn.contains('net payable') || fn.contains('taxable amount')) {
                    // Net amount = base before tax — highest priority, always overwrite
                    result.put('amount', value.replaceAll('[^0-9.]', ''));

                } else if ((fn.contains('grand total') || fn.contains('invoice total') || fn.contains('invoice value') ||
                            fn.contains('total amount') || fn.contains('month charges')) &&
                           !fn.contains('tax') && !fn.contains('cgst') && !fn.contains('sgst') &&
                           !fn.contains('igst') && !fn.contains('discount') && !fn.contains('advance')) {
                    // Grand total — only fill if net amount not already set
                    if (String.isBlank(result.get('amount'))) result.put('amount', value.replaceAll('[^0-9.]', ''));

                // ── Date ──
                } else if ((fn.contains('invoice date') || fn.contains('bill date') ||
                            fn.contains('tax invoice date') || fn == 'date') &&
                           !fn.contains('due') && !fn.contains('expiry') && !fn.contains('po date') &&
                           !fn.contains('delivery') && !fn.contains('supply')) {
                    if (String.isBlank(result.get('date'))) result.put('date', formatDate(value));

                // ── Tax Code — only set if mapTaxCode returns non-blank ──
                } else if (fn.contains('tax rate')     || fn.contains('gst rate')     || fn.contains('tax type')    ||
                           fn.contains('tax code')     || fn.contains('igst rate')    || fn.contains('cgst rate')   ||
                           fn.contains('sgst rate')    || fn.contains('gst type')     || fn.contains('tax percent') ||
                           fn.contains('igst percent') || fn.contains('cgst percent') || fn.contains('sgst percent') ||
                           fn.contains('gst percent')  || fn == 'igst' || fn == 'cgst' || fn == 'sgst') {
                    if (String.isBlank(result.get('taxCode'))) {
                        String tc = mapTaxCode(value);
                        if (!String.isBlank(tc)) result.put('taxCode', tc);
                    }

                // ── Currency ──
                } else if (fn.contains('currency')) {
                    result.put('currency', mapCurrency(value));

                // ── Location — billing/buyer address overwrites vendor address ──
                } else if (fn.contains('billing address') || fn.contains('ship to address') ||
                           fn.contains('buyer address')   || fn.contains('customer address') ||
                           fn.contains('delivery address') || fn.contains('shipping address')) {
                    result.put('location', value);
                    String pincode = mapRegionFromPincode(value);
                    if (!String.isBlank(pincode)) result.put('regionCode', pincode);

                } else if (fn.contains('vendor address') || fn.contains('supplier address') ||
                           fn.contains('vendor city')     || fn == 'location' ||
                           fn.contains('place of supply') || fn == 'address') {
                    if (String.isBlank(result.get('location'))) result.put('location', value);
                    if (String.isBlank(result.get('regionCode'))) {
                        String pincode = mapRegionFromPincode(value);
                        if (!String.isBlank(pincode)) result.put('regionCode', pincode);
                    }

                // ── Description ──
                } else if ((fn.contains('description') || fn.contains('particulars') ||
                            fn.contains('narration')   || fn.contains('goods description') ||
                            fn.contains('services description') || fn.contains('product description')) &&
                           !fn.contains('code') && !fn.contains('number') && !fn.contains('no.') && !fn.contains('count')) {
                    if (String.isBlank(result.get('description'))) result.put('description', value);
                }
            }

            // ── Default currency to INR if nothing detected ──
            if (String.isBlank(result.get('currency'))) result.put('currency', 'Indian Rupee');

            // ── Auto-build description from vendor name if still blank ──
            if (String.isBlank(result.get('description'))) {
                String vendorName = '';
                for (Object fieldObj : fields) {
                    Map<String,Object> f2    = (Map<String,Object>) fieldObj;
                    String             fName = ((String) f2.get('FieldName')).toLowerCase();
                    List<Object>       vals  = (List<Object>) f2.get('Values');
                    if (vals == null || vals.isEmpty()) continue;
                    Object vObj = ((Map<String,Object>) vals[0]).get('Value');
                    String v    = vObj != null ? String.valueOf(vObj) : '';
                    if (String.isBlank(v) || v == 'null') continue;
                    if (fName.contains('vendor name') || fName.contains('supplier name') || fName.contains('party name'))
                        vendorName = v;
                }
                if (!String.isBlank(vendorName)) result.put('description', 'Bill from ' + vendorName);
            }

        } catch (Exception e) {
            System.debug('=== PARSE ERROR: ' + e.getMessage() + ' | ' + e.getStackTraceString());
        }

        System.debug('╔══ OUR MAPPED VALUES ══╗');
System.debug('║ amount      = ' + result.get('amount'));
System.debug('║ date        = ' + result.get('date'));
System.debug('║ gstin       = ' + result.get('gstin'));
System.debug('║ currency    = ' + result.get('currency'));
System.debug('║ taxCode     = ' + result.get('taxCode'));
System.debug('║ expenseType = ' + result.get('expenseType'));
System.debug('║ location    = ' + result.get('location'));
System.debug('║ regionCode  = ' + result.get('regionCode'));
System.debug('║ description = ' + result.get('description'));
System.debug('╚═══════════════════════╝');
        return result;
    }

    private static String formatDate(String rawDate) {
        if (String.isBlank(rawDate)) return '';
        try {
            String d = rawDate.trim().split('T')[0]; // strip time if ISO
            // DD/MM/YYYY or DD-MM-YYYY -> YYYY-MM-DD
            String sep = d.contains('/') ? '/' : (d.contains('-') ? '-' : null);
            if (sep != null) {
                List<String> parts = d.split(sep == '-' ? '-' : '/');
                if (parts.size() == 3 && parts[0].length() <= 2) {
                    return parts[2] + '-' + parts[1].leftPad(2, '0') + '-' + parts[0].leftPad(2, '0');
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
