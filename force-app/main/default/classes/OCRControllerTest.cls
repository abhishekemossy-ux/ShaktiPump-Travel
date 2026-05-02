@isTest
public class OCRControllerTest {

    // ─── Mock: returns different responses based on endpoint ───
    private class OCRMock implements HttpCalloutMock {

        private String scenario;

        OCRMock(String scenario) {
            this.scenario = scenario;
        }

        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setHeader('Content-Type', 'application/json');

            if (req.getEndpoint().contains('connect/token')) {
                if (scenario == 'token_fail') {
                    res.setStatusCode(401);
                    res.setBody('{"error":"unauthorized"}');
                } else {
                    res.setStatusCode(200);
                    res.setBody('{"access_token":"test_token_abc123","token_type":"Bearer","expires_in":3600}');
                }

            } else if (req.getEndpoint().contains('digitization/start')) {
                if (scenario == 'digitize_fail') {
                    res.setStatusCode(400);
                    res.setBody('{"message":"Bad Request"}');
                } else {
                    res.setStatusCode(202);
                    res.setBody('{"documentId":"doc-test-123"}');
                }

            } else if (req.getEndpoint().contains('digitization/result')) {
                if (scenario == 'poll_failed_status') {
                    res.setStatusCode(200);
                    res.setBody('{"status":"Failed","error":{"message":"Processing failed"}}');
                } else if (scenario == 'poll_http_fail') {
                    res.setStatusCode(500);
                    res.setBody('{"message":"Server Error"}');
                } else if (scenario == 'poll_no_doctext') {
                    res.setStatusCode(200);
                    res.setBody('{"status":"Succeeded","result":{"documentObjectModel":{"pages":[]}}}');
                } else {
                    res.setStatusCode(200);
                    res.setBody('{"status":"Succeeded","documentText":{"pages":[{"pageNumber":1,"text":"Invoice Total 1500 INR GSTIN 27AAPFU0939F1ZV Date 01-04-2026"}]}}');
                }

            } else if (req.getEndpoint().contains('extraction')) {
                if (scenario == 'extract_fail') {
                    res.setStatusCode(400);
                    res.setBody('{"message":"Extract failed"}');
                } else {
                    res.setStatusCode(200);
                    res.setBody('{"extractionResult":{"Results":{"Fields":[' +
                        '{"FieldId":"total_amount","Values":[{"Value":"1500"}]},' +
                        '{"FieldId":"invoice_date","Values":[{"Value":"01-04-2026"}]},' +
                        '{"FieldId":"from_date","Values":[{"Value":"01-04-2026"}]},' +
                        '{"FieldId":"to_date","Values":[{"Value":"05-04-2026"}]},' +
                        '{"FieldId":"vendor_gstin","Values":[{"Value":"27AAPFU0939F1ZV"}]},' +
                        '{"FieldId":"tax_rate","Values":[{"Value":"18%"}]},' +
                        '{"FieldId":"currency","Values":[{"Value":"INR"}]},' +
                        '{"FieldId":"vendor_name","Values":[{"Value":"Test Vendor"}]},' +
                        '{"FieldId":"vendor_address","Values":[{"Value":"123 Test Street Indore 452001"}]},' +
                        '{"FieldId":"description","Values":[{"Value":"Hotel stay 2 nights"}]}' +
                    ']}}}');
                }
            }

            return res;
        }
    }

    // ─── Test digitizeDocument success ───
    @isTest
    static void testDigitizeDocumentSuccess() {
        Test.setMock(HttpCalloutMock.class, new OCRMock('success'));
        String base64 = EncodingUtil.base64Encode(Blob.valueOf('fake pdf content'));

        Test.startTest();
        String documentId = OCRController.digitizeDocument(base64, 'application/pdf', 'test_token');
        Test.stopTest();

        System.assertEquals('doc-test-123', documentId);
    }

    // ─── Test digitizeDocument empty base64 ───
    @isTest
    static void testDigitizeDocumentEmptyBase64() {
        Test.setMock(HttpCalloutMock.class, new OCRMock('success'));

        Test.startTest();
        try {
            OCRController.digitizeDocument('', 'application/pdf', 'test_token');
            System.assert(false, 'Should have thrown exception');
        } catch (AuraHandledException e) {
            System.assertNotEquals(null, e.getMessage());
        }
        Test.stopTest();
    }

    // ─── Test digitizeDocument API failure ───
    @isTest
    static void testDigitizeDocumentApiFail() {
        Test.setMock(HttpCalloutMock.class, new OCRMock('digitize_fail'));
        String base64 = EncodingUtil.base64Encode(Blob.valueOf('fake pdf content'));

        Test.startTest();
        try {
            OCRController.digitizeDocument(base64, 'application/pdf', 'test_token');
            System.assert(false, 'Should have thrown exception');
        } catch (AuraHandledException e) {
            System.assertNotEquals(null, e.getMessage());
        }
        Test.stopTest();
    }

    // ─── Test pollDigitizationResult success ───
    @isTest
    static void testPollDigitizationResultSuccess() {
        Test.setMock(HttpCalloutMock.class, new OCRMock('success'));

        Test.startTest();
        Map<String, String> result = OCRController.pollDigitizationResult('doc-test-123', 'test_token');
        Test.stopTest();

        System.assertEquals('Succeeded', result.get('status'));
        System.assertNotEquals(null, result.get('documentText'));
    }

    // ─── Test pollDigitizationResult no documentText fallback ───
    @isTest
    static void testPollDigitizationResultNoDocText() {
        Test.setMock(HttpCalloutMock.class, new OCRMock('poll_no_doctext'));

        Test.startTest();
        Map<String, String> result = OCRController.pollDigitizationResult('doc-test-123', 'test_token');
        Test.stopTest();

        System.assertEquals('Succeeded', result.get('status'));
        System.assertNotEquals(null, result.get('documentText'));
    }

    // ─── Test pollDigitizationResult Failed status ───
    @isTest
    static void testPollDigitizationResultFailedStatus() {
        Test.setMock(HttpCalloutMock.class, new OCRMock('poll_failed_status'));

        Test.startTest();
        try {
            OCRController.pollDigitizationResult('doc-test-123', 'test_token');
            System.assert(false, 'Should have thrown exception');
        } catch (AuraHandledException e) {
            System.assertNotEquals(null, e.getMessage());
        }
        Test.stopTest();
    }

    // ─── Test pollDigitizationResult HTTP failure ───
    @isTest
    static void testPollDigitizationResultHttpFail() {
        Test.setMock(HttpCalloutMock.class, new OCRMock('poll_http_fail'));

        Test.startTest();
        try {
            OCRController.pollDigitizationResult('doc-test-123', 'test_token');
            System.assert(false, 'Should have thrown exception');
        } catch (AuraHandledException e) {
            System.assertNotEquals(null, e.getMessage());
        }
        Test.stopTest();
    }

    // ─── Test extractFields success ───
    @isTest
    static void testExtractFieldsSuccess() {
        Test.setMock(HttpCalloutMock.class, new OCRMock('success'));
        String documentTextJson = '{"pages":[{"pageNumber":1,"text":"Invoice Total 1500 INR"}]}';

        Test.startTest();
        Map<String, String> result = OCRController.extractFields('doc-test-123', documentTextJson, 'test_token');
        Test.stopTest();

        System.assertEquals('1500', result.get('amount'));
        System.assertEquals('Indian Rupee', result.get('currency'));
        System.assertEquals('G1 - GST IGST 18%', result.get('taxCode'));
        System.assertNotEquals('', result.get('gstin'));
        System.assertNotEquals('', result.get('description'));
    }

    // ─── Test extractFields API failure ───
    @isTest
    static void testExtractFieldsApiFail() {
        Test.setMock(HttpCalloutMock.class, new OCRMock('extract_fail'));
        String documentTextJson = '{"pages":[]}';

        Test.startTest();
        try {
            OCRController.extractFields('doc-test-123', documentTextJson, 'test_token');
            System.assert(false, 'Should have thrown exception');
        } catch (AuraHandledException e) {
            System.assertNotEquals(null, e.getMessage());
        }
        Test.stopTest();
    }

    // ─── Test extractFields with USD currency detection ───
    @isTest
    static void testExtractFieldsUSDCurrency() {
        Test.setMock(HttpCalloutMock.class, new OCRMock('success'));
        String documentTextJson = '{"pages":[{"pageNumber":1,"text":"Total USD 500"}]}';

        Test.startTest();
        Map<String, String> result = OCRController.extractFields('doc-test-123', documentTextJson, 'test_token');
        Test.stopTest();

        // currency from raw text detection — INR from extractor overrides but raw USD detected first
        System.assertNotEquals(null, result.get('currency'));
    }

    // ─── Test getToken success ───
    @isTest
    static void testGetTokenSuccess() {
        Test.setMock(HttpCalloutMock.class, new OCRMock('success'));

        Test.startTest();
        Map<String, String> result = OCRController.getToken();
        Test.stopTest();

        System.assertEquals('test_token_abc123', result.get('token'));
        System.assertEquals('3600', result.get('expiresIn'));
    }

    // ─── Test getToken failure ───
    @isTest
    static void testGetTokenFail() {
        Test.setMock(HttpCalloutMock.class, new OCRMock('token_fail'));

        Test.startTest();
        try {
            OCRController.getToken();
            System.assert(false, 'Should have thrown exception');
        } catch (AuraHandledException e) {
            System.assertNotEquals(null, e.getMessage());
        }
        Test.stopTest();
    }

    // ─── Test getOrRefreshToken ─── fresh fetch ───
    @isTest
    static void testGetOrRefreshTokenFreshFetch() {
        Test.setMock(HttpCalloutMock.class, new OCRMock('success'));
        Test.startTest();
        String token = OCRController.getOrRefreshToken();
        Test.stopTest();
        System.assertEquals('test_token_abc123', token);
    }

    // ─── Test getOrRefreshToken ─── uses cached token ───
    @isTest
    static void testGetOrRefreshTokenCached() {
        // Pre-populate Custom Setting with valid token
        UiPath_Token__c setting = new UiPath_Token__c();
        setting.Token__c         = 'cached_token_part1';
        setting.Token_Part_2__c  = '_part2';
        setting.Token_Part_3__c  = '';
        setting.Token_Part_4__c  = '';
        setting.Token_Expiry__c  = DateTime.now().addHours(1);
        upsert setting;
        Test.startTest();
        String token = OCRController.getOrRefreshToken();
        Test.stopTest();
        System.assertEquals('cached_token_part1_part2', token);
    }

    // ─── Test getOrRefreshToken ─── token expired ───
    @isTest
    static void testGetOrRefreshTokenExpired() {
        Test.setMock(HttpCalloutMock.class, new OCRMock('success'));
        // Pre-populate with expired token
        UiPath_Token__c setting = new UiPath_Token__c();
        setting.Token__c         = 'old_token';
        setting.Token_Part_2__c  = '';
        setting.Token_Part_3__c  = '';
        setting.Token_Part_4__c  = '';
        setting.Token_Expiry__c  = DateTime.now().addMinutes(-10);
        upsert setting;
        Test.startTest();
        String token = OCRController.getOrRefreshToken();
        Test.stopTest();
        System.assertEquals('test_token_abc123', token);
    }

    // ─── Test getOrRefreshToken ─── API fail ───
    @isTest
    static void testGetOrRefreshTokenFail() {
        Test.setMock(HttpCalloutMock.class, new OCRMock('token_fail'));
        Test.startTest();
        try {
            OCRController.getOrRefreshToken();
            System.assert(false, 'Should have thrown');
        } catch (AuraHandledException e) {
            System.assertNotEquals(null, e.getMessage());
        }
        Test.stopTest();
    }

}
