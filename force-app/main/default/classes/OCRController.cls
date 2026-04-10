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
            req.setEndpoint(BASE_URL + '/digitization/start?api-version=1.0');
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
            'amount' => '', 'date' => '', 'gstin' => '', 'taxCode' => '',
            'currency' => '', 'description' => '', 'location' => '',
            'expenseType' => '', 'regionCode' => ''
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

                System.debug('=== FIELD: ' + fieldName + ' = ' + value);

                // ── Amount ──
                if (fieldName == 'Total Amount' || fieldName == 'Invoice Total' ||
                    fieldName == 'Grand Total'  || fieldName == 'Taxable Amount' ||
                    fieldName == 'Grand Total Amount' || fieldName == 'Month Charges') {
                    if (String.isBlank(result.get('amount')))
                        result.put('amount', value.replaceAll('[^0-9.]', ''));

                // ── Date ──
                } else if (fieldName == 'Invoice Date' || fieldName == 'Date' ||
                           fieldName == 'Bill Date'    || fieldName == 'Tax Invoice Date') {
                    if (String.isBlank(result.get('date')))
                        result.put('date', formatDate(value));

                // ── GSTIN ──
                } else if (fieldName == 'Vendor GSTIN'   || fieldName == 'GSTIN' ||
                           fieldName == 'Supplier GSTIN' || fieldName == 'Buyer GSTIN' ||
                           fieldName == 'Recipient GSTIN') {
                    if (String.isBlank(result.get('gstin')))
                        result.put('gstin', value);

                // ── Currency ──
                } else if (fieldName == 'currency' || fieldName == 'Currency' || fieldName == 'Currency Code') {
                    result.put('currency', mapCurrency(value));

                // ── Tax Code ──
                } else if (fieldName == 'Tax Type'         || fieldName == 'Tax Code' ||
           fieldName == 'Tax Code Applied' || fieldName == 'GST Type' ||
           fieldName == 'Tax Rate'         || fieldName == 'IGST Rate' ||
           fieldName == 'GST Rate'         || fieldName == 'Tax Amount' ||
           fieldName == 'IGST Percentage'  || fieldName == 'CGST Percentage' ||
           fieldName == 'SGST Percentage'  || fieldName == 'GST Percentage') {
                    if (String.isBlank(result.get('taxCode')))
                        result.put('taxCode', mapTaxCode(value));

                // ── Expense Type ──
                } else if (fieldName == 'Document Type' || fieldName == 'Invoice Type' ||
                           fieldName == 'Category'      || fieldName == 'Service Type' ||
                           fieldName == 'Supply Type'   || fieldName == 'Expense Type') {
                    if (String.isBlank(result.get('expenseType')))
                        result.put('expenseType', mapExpenseType(value));

                // ── Location — full address string ──
                } else if (fieldName == 'Vendor Address'  || fieldName == 'Supplier Address' ||
                           fieldName == 'Billing Address' || fieldName == 'Ship To Address'  ||
                           fieldName == 'Vendor City'     || fieldName == 'Location'         ||
                           fieldName == 'Place of Supply' || fieldName == 'Address') {
                    if (String.isBlank(result.get('location')))
                        result.put('location', value);
                    // Also extract pincode for regionCode
                    if (String.isBlank(result.get('regionCode'))) {
                        String pincode = mapRegionFromPincode(value);
                        if (!String.isBlank(pincode)) result.put('regionCode', pincode);
                    }

                // ── Description ──
                } else if (fieldName == 'Description'      || fieldName == 'Item Description' ||
                           fieldName == 'Goods Description' || fieldName == 'Particulars'     ||
                           fieldName == 'Narration'         || fieldName == 'Product Description' ||
                           fieldName == 'Services Description') {
                    if (String.isBlank(result.get('description')))
                        result.put('description', value);
                }
            }
            // ── Auto-detect Expense Type from all field values if not found ──
if (String.isBlank(result.get('expenseType'))) {
    String allValues = '';
    for (Object fieldObj : fields) {
        Map<String,Object> f2   = (Map<String,Object>) fieldObj;
        List<Object>       vals = (List<Object>) f2.get('Values');
        if (vals == null || vals.isEmpty()) continue;
        Object vObj = ((Map<String,Object>) vals[0]).get('Value');
        String v    = vObj != null ? String.valueOf(vObj) : '';
        if (!String.isBlank(v) && v != 'null') allValues += ' ' + v.toLowerCase();
    }
    String mapped = mapExpenseType(allValues);
    if (!String.isBlank(mapped)) result.put('expenseType', mapped);
}

// ── Default currency to INR ──
if (String.isBlank(result.get('currency'))) result.put('currency', 'Indian Rupee');

            // ── Default currency to INR ──
            if (String.isBlank(result.get('currency'))) result.put('currency', 'Indian Rupee');

            // ── Auto-build description from vendor name if not extracted ──
            if (String.isBlank(result.get('description'))) {
                String vendorName = '';
                String docType    = '';
                for (Object fieldObj : fields) {
                    Map<String,Object> f2   = (Map<String,Object>) fieldObj;
                    String             fName = (String) f2.get('FieldName');
                    List<Object>       vals  = (List<Object>) f2.get('Values');
                    if (vals == null || vals.isEmpty()) continue;
                    Object vObj = ((Map<String,Object>) vals[0]).get('Value');
                    String v    = vObj != null ? String.valueOf(vObj) : '';
                    if (String.isBlank(v) || v == 'null') continue;
                    if (fName == 'Vendor Name' || fName == 'Supplier Name') vendorName = v;
                    if (fName == 'Document Type' || fName == 'Invoice Type') docType = v;
                }
                String autoDesc = '';
                if (!String.isBlank(vendorName)) autoDesc += 'Bill from ' + vendorName;
                if (!String.isBlank(docType))    autoDesc += (String.isBlank(autoDesc) ? '' : ' - ') + docType;
                if (!String.isBlank(autoDesc))   result.put('description', autoDesc);
            }

        } catch (Exception e) {
            System.debug('=== PARSE ERROR: ' + e.getMessage());
        }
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
        return '1007 - Air Fare';
    if (v.contains('train') || v.contains('rail'))
        return '1008 - Train';
    if (v.contains('bus'))
        return '1009 - Bus';
    if (v.contains('taxi') || v.contains('cab') || v.contains('uber') || v.contains('auto') || v.contains('rickshaw'))
        return '1010 - Taxi';
    if (v.contains('local conveyance') || v.contains('conveyance'))
        return '1001 - Local Conveyance';
    if (v.contains('hotel') || v.contains('lodge') || v.contains('lodging') || v.contains('boarding') ||
        v.contains('accommodation') || v.contains('room') || v.contains('stay'))
        return '1000 - Lodging / Boarding';
    if (v.contains('food') || v.contains('meal') || v.contains('restaurant') ||
        v.contains('dining') || v.contains('cafe') || v.contains('canteen'))
        return '1006 - Entertainment';
    if (v.contains('stationery') || v.contains('stationary') || v.contains('office supply'))
        return '1004 - Stationery Charges';
    if (v.contains('communication') || v.contains('phone') || v.contains('mobile') || v.contains('internet'))
        return '1005 - Communication';
    if (v.contains('logistic') || v.contains('supply') || v.contains('installation') ||
        v.contains('transport') || v.contains('freight') || v.contains('cargo') || v.contains('courier'))
        return '1003 - Others';
    return '';
}

// ── Currency Mapping by symbol or name ──
private static String mapCurrency(String uipathValue) {
    if (String.isBlank(uipathValue)) return 'Indian Rupee'; // default
    String v = uipathValue.toUpperCase();
    if (v.contains('₹')      || v.contains('INR') || 
        v.contains('RS')     || v.contains('RUPEE'))  return 'Indian Rupee';
    if (v.contains('$')      || v.contains('USD') || 
        v.contains('DOLLAR'))                          return 'US Dollar';
    return 'Indian Rupee'; // default to INR
}

// ── Tax Code Mapping ──
private static String mapTaxCode(String uipathValue) {
    if (String.isBlank(uipathValue)) return '';
    String v = uipathValue.toUpperCase().trim();
    
    // Direct number check — UiPath returns just "18" or "5"
    if (v == '5'  || v == '5.0')  return 'G6 - GST IGST 5%';
    if (v == '18' || v == '18.0') return 'G1 - GST IGST 18%';
    
    // With % sign
    if (v.contains('5%'))  return 'G6 - GST IGST 5%';
    if (v.contains('18%')) return 'G1 - GST IGST 18%';
    
    // Any GST keyword — default 18%
    if (v.contains('GST') || v.contains('IGST') || 
        v.contains('CGST')|| v.contains('SGST') || 
        v.contains('TAX')) return 'G1 - GST IGST 18%';
    
    return 'G1 - GST IGST 18%'; // always default 18%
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
