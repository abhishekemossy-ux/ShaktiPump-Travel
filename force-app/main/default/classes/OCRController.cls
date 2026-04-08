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
            System.debug('=== OCR DIGITIZE START ===');
            System.debug('contentType: ' + contentType);
            System.debug('base64Data length: ' + (base64Data != null ? base64Data.length() : 0));

            String ext      = contentType != null && contentType.contains('pdf') ? 'pdf' :
                              contentType != null && contentType.contains('png') ? 'png' : 'jpg';
            String fileName = 'bill.' + ext;
            String boundary = 'SFBoundary12345';

            // Clean base64
            String cleanBase64 = base64Data.replaceAll('[\r\n\t ]', '');
            Integer rem = Math.mod(cleanBase64.length(), 4);
            if (rem == 1) cleanBase64 += 'A==';
            else if (rem == 2) cleanBase64 += '==';
            else if (rem == 3) cleanBase64 += '=';

            // Build header string
            String headerStr = '--' + boundary + '\r\n' +
                'Content-Disposition: form-data; name="file"; filename="' + fileName + '"\r\n' +
                'Content-Type: ' + contentType + '\r\n\r\n';
            String footerStr = '\r\n--' + boundary + '--\r\n';

            // KEY FIX: pad header to multiple of 3 bytes so base64 boundary aligns
            // base64 encodes 3 bytes -> 4 chars. If header is not multiple of 3,
            // the file bytes shift and corrupt the image.
            Integer headerLen = headerStr.length();
            Integer padNeeded = Math.mod(3 - Math.mod(headerLen, 3), 3);
            String padding = padNeeded == 1 ? ' ' : (padNeeded == 2 ? '  ' : '');
            String paddedHeader = headerStr + padding;

            String headerB64 = EncodingUtil.base64Encode(Blob.valueOf(paddedHeader));
            String footerB64 = EncodingUtil.base64Encode(Blob.valueOf(footerStr));

            // Concatenate all as base64 then decode as single blob
            String combined = headerB64 + cleanBase64 + footerB64;
            Integer remC = Math.mod(combined.length(), 4);
            if (remC != 0) combined += '===='.substring(0, 4 - remC);

            Blob bodyBlob = EncodingUtil.base64Decode(combined);
            System.debug('bodyBlob size bytes: ' + bodyBlob.size());

            HttpRequest req = new HttpRequest();
            req.setEndpoint(BASE_URL + '/digitization/start?api-version=1.0');
            req.setMethod('POST');
            req.setHeader('Authorization', 'Bearer ' + token);
            req.setHeader('Content-Type', 'multipart/form-data; boundary=' + boundary);
            req.setBodyAsBlob(bodyBlob);
            req.setTimeout(60000);

            System.debug('Sending HTTP request...');
            HttpResponse res = new Http().send(req);
            System.debug('Response status: ' + res.getStatusCode());
            System.debug('Response body: ' + res.getBody());

            writeLog(step, res.getStatusCode(), res.getBody().left(2000), null);

            if (res.getStatusCode() != 202 && res.getStatusCode() != 200) {
                throw new AuraHandledException('Digitize failed (' + res.getStatusCode() + '): ' + res.getBody());
            }

            Map<String,Object> result = (Map<String,Object>) JSON.deserializeUntyped(res.getBody());
            String docId = (String) result.get('documentId');
            System.debug('documentId: ' + docId);
            return docId;

        } catch (AuraHandledException e) {
            System.debug('AuraHandledException in DIGITIZE: ' + e.getMessage());
            throw e;
        } catch (Exception e) {
            System.debug('Exception in DIGITIZE: ' + e.getMessage());
            System.debug('Stack: ' + e.getStackTraceString());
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

            return parseExtractionResult(res.getBody());

        } catch (AuraHandledException e) {
            throw e;
        } catch (Exception e) {
            writeLog(step, 0, e.getMessage(), documentId);
            throw new AuraHandledException('Extract error: ' + e.getMessage());
        }
    }

    // ─── Parse extraction response ───
   private static Map<String, String> parseExtractionResult(String responseBody) {
    Map<String, String> result = new Map<String, String>{
        'amount' => '', 'date' => '', 'gstin' => ''
    };
    try {
        Map<String,Object> root             = (Map<String,Object>) JSON.deserializeUntyped(responseBody);
        Map<String,Object> extractionResult = (Map<String,Object>) root.get('extractionResult');
        if (extractionResult == null) return result;

        Map<String,Object> resultsDoc = (Map<String,Object>) extractionResult.get('ResultsDocument');
        if (resultsDoc == null) return result;

        List<Object> fields = (List<Object>) resultsDoc.get('Fields');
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

            if (fieldName == 'Total Amount' || fieldName == 'Invoice Total' || fieldName == 'Grand Total' || fieldName == 'Taxable Amount') {
                if (String.isBlank(result.get('amount'))) result.put('amount', value.replaceAll('[^0-9.]', ''));
            } else if (fieldName == 'Invoice Date' || fieldName == 'Date' || fieldName == 'Bill Date' || fieldName == 'Tax Invoice Date') {
                if (String.isBlank(result.get('date'))) result.put('date', formatDate(value));
            } else if (fieldName == 'Vendor GSTIN' || fieldName == 'GSTIN' || fieldName == 'Supplier GSTIN' || fieldName == 'Buyer GSTIN' || fieldName == 'Recipient GSTIN') {
                if (String.isBlank(result.get('gstin'))) result.put('gstin', value);
            }
        }
    } catch (Exception e) {
        System.debug('=== PARSE ERROR: ' + e.getMessage());
    }
    return result;
}

    // ─── Write log to OCR_Log__c ───
    private static String formatDate(String rawDate) {
        if (String.isBlank(rawDate)) return '';
        try {
            String d = rawDate.trim().split('T')[0]; // strip time if ISO
            // Handle DD/MM/YYYY -> YYYY-MM-DD
            if (d.contains('/')) {
                List<String> parts = d.split('/');
                if (parts.size() == 3) {
                    return parts[2] + '-' + parts[1].leftPad(2, '0') + '-' + parts[0].leftPad(2, '0');
                }
            }
            return d;
        } catch (Exception e) { return ''; }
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
