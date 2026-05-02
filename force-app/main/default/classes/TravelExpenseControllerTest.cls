@isTest
public class TravelExpenseControllerTest {

    static Travel_Expense__c createExpense(Id countryId) {
        Travel_Expense__c exp = new Travel_Expense__c(
            Start_Date_Time__c = DateTime.newInstance(2026, 4, 1, 10, 0, 0),
            End_Date_Time__c   = DateTime.newInstance(2026, 4, 5, 10, 0, 0),
            CountryR__c        = countryId,
            Location__c        = 'Indore',
            Company_Paid__c    = false,
            Status__c          = 'Draft'
        );
        insert exp;
        return exp;
    }

    static Travel_Expense_Line__c createLine(Id expenseId) {
        Travel_Expense_Line__c line = new Travel_Expense_Line__c(
            Name              = 'Travel - 500',
            Travel_Expense__c = expenseId,
            Expense_Type__c   = 'Travel',
            Amount__c         = 500,
            Currency__c       = 'Indian Rupee',
            From_Date__c      = Date.newInstance(2026, 4, 1),
            To_Date__c        = Date.newInstance(2026, 4, 5)
        );
        insert line;
        return line;
    }

    @TestSetup
    static void setupTestData() {
        Country__c country = new Country__c(Name = 'India', Show_Region__c = true, Code__c = 'IN');
        insert country;

        State__c state = new State__c(
            Name = 'Madhya Pradesh', Country__c = country.Id,
            State_Code__c = 'MP', Region_State__c = '34'
        );
        insert state;

        District__c district = new District__c(
            Name = 'Indore', State__c = state.Id, District_Code__c = 'IN-34-3425'
        );
        insert district;

        Tehsils__c tehsil = new Tehsils__c(
            Name = 'INDORE', District__c = district.Id,
            Region_Code__c = '10356', Grade__c = 'A',
            City_Name__c = 'Indore', Tehsil_Code__c = 'IDR-01'
        );
        insert tehsil;
    }

    @isTest
    static void testGetCountries() {
        Test.startTest();
        List<Country__c> countries = TravelExpenseController.getCountries();
        Test.stopTest();
        System.assertNotEquals(0, countries.size());
        System.assertEquals('India', countries[0].Name);
    }

    @isTest
    static void testGetStates() {
        Country__c country = [SELECT Id FROM Country__c LIMIT 1];
        Test.startTest();
        List<State__c> states = TravelExpenseController.getStates(country.Id);
        Test.stopTest();
        System.assertNotEquals(0, states.size());
    }

    @isTest
    static void testGetDistricts() {
        State__c state = [SELECT Id FROM State__c LIMIT 1];
        Test.startTest();
        List<District__c> districts = TravelExpenseController.getDistricts(state.Id);
        Test.stopTest();
        System.assertNotEquals(0, districts.size());
    }

    @isTest
    static void testGetTehsils() {
        District__c district = [SELECT Id FROM District__c LIMIT 1];
        Test.startTest();
        List<Tehsils__c> tehsils = TravelExpenseController.getTehsils(district.Id);
        Test.stopTest();
        System.assertNotEquals(0, tehsils.size());
        System.assertEquals('10356', tehsils[0].Region_Code__c);
    }

    // ─── Mock for SAP Tehsil API ───
    private class SAPTehsilMock implements HttpCalloutMock {
        private Boolean fail;
        SAPTehsilMock(Boolean fail) { this.fail = fail; }
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setHeader('Content-Type', 'application/json');
            if (fail) {
                res.setStatusCode(500);
                res.setBody('{"error":"Internal Server Error"}');
            } else {
                res.setStatusCode(200);
                res.setBody('{"status":"True","message":"Data Fetched Successfully","response":[' +
                    '{"mandt":"900","tehsil":10097,"pincode":"335501","land1":"IN","regio":"34",' +
                    '"district":"3425","tehsilText":"BHADRA","block":"","grd":"D",' +
                    '"latitude":"29.09","longitude":"75.18"},' +
                    '{"mandt":"900","tehsil":10098,"pincode":"335063","land1":"IN","regio":"34",' +
                    '"district":"3425","tehsilText":"HANUMANGARH","block":"","grd":"C",' +
                    '"latitude":"29.83","longitude":"74.44"}' +
                ']}');
            }
            return res;
        }
    }

    // ─── Mock for SAP Expense Limit API ───
    private class SAPLimitMock implements HttpCalloutMock {
        private String scenario;
        SAPLimitMock(String scenario) { this.scenario = scenario; }
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setHeader('Content-Type', 'application/json');
            if (scenario == 'success') {
                res.setStatusCode(200);
                res.setBody('{"status":"True","message":"Limit fetched successfully","response":"2300.00"}');
            } else if (scenario == 'false_status') {
                res.setStatusCode(200);
                res.setBody('{"status":"False","message":"No data","response":""}');
            } else {
                res.setStatusCode(500);
                res.setBody('{"error":"Server Error"}');
            }
            return res;
        }
    }

    @isTest
    static void testGetTehsilsFromSAPSuccess() {
        District__c district = [SELECT Id FROM District__c LIMIT 1];
        Test.setMock(HttpCalloutMock.class, new SAPTehsilMock(false));
        Test.startTest();
        List<Map<String, String>> result = TravelExpenseController.getTehsilsFromSAP(district.Id);
        Test.stopTest();
        System.assertEquals(2, result.size());
        System.assertEquals('10097', result[0].get('tehsil'));
        System.assertEquals('BHADRA', result[0].get('tehsilText'));
        System.assertEquals('D', result[0].get('grd'));
        System.assertEquals('335501', result[0].get('pincode'));
    }

    @isTest
    static void testGetTehsilsFromSAPFail() {
        District__c district = [SELECT Id FROM District__c LIMIT 1];
        Test.setMock(HttpCalloutMock.class, new SAPTehsilMock(true));
        Test.startTest();
        try {
            TravelExpenseController.getTehsilsFromSAP(district.Id);
            System.assert(false, 'Should have thrown exception');
        } catch (AuraHandledException e) {
            System.assertNotEquals(null, e.getMessage());
        }
        Test.stopTest();
    }

    @isTest
    static void testSaveTravelExpenseInsert() {
        Country__c country = [SELECT Id FROM Country__c LIMIT 1];
        // Get a valid Cost Center picklist value
        Schema.DescribeFieldResult dfr = Travel_Expense__c.Cost_Center__c.getDescribe();
        String costCenter = dfr.getPicklistValues().isEmpty() ? '' : dfr.getPicklistValues()[0].getValue();
        Test.startTest();
        Map<String, String> result = TravelExpenseController.saveTravelExpense(
            null, '2026-04-01T10:00', '2026-04-05T10:00',
            country.Id, 'Indore', costCenter, false, 'Draft',
            new List<Travel_Expense_Line__c>()
        );
        Test.stopTest();
        System.assertNotEquals(null, result.get('headerId'));
        System.assertNotEquals(null, result.get('headerName'));
    }

    @isTest
    static void testSaveTravelExpenseUpdate() {
        Country__c country = [SELECT Id FROM Country__c LIMIT 1];
        Travel_Expense__c exp = createExpense(country.Id);
        Schema.DescribeFieldResult dfr = Travel_Expense__c.Cost_Center__c.getDescribe();
        String costCenter = dfr.getPicklistValues().isEmpty() ? '' : dfr.getPicklistValues()[0].getValue();
        Test.startTest();
        Map<String, String> result = TravelExpenseController.saveTravelExpense(
            exp.Id, '2026-04-01T10:00', '2026-04-05T10:00',
            country.Id, 'Bhopal', costCenter, false, 'Draft',
            new List<Travel_Expense_Line__c>()
        );
        Test.stopTest();
        System.assertEquals(exp.Id, result.get('headerId'));
        Travel_Expense__c updated = [SELECT Location__c FROM Travel_Expense__c WHERE Id = :exp.Id];
        System.assertEquals('Bhopal', updated.Location__c);
    }

    @isTest
    static void testSaveTravelExpenseException() {
        Test.startTest();
        try {
            TravelExpenseController.saveTravelExpense(
                null, 'invalid', 'invalid', null,
                'Indore', '', false, 'Draft',
                new List<Travel_Expense_Line__c>()
            );
            System.assert(false, 'Should have thrown');
        } catch (AuraHandledException e) {
            System.assertNotEquals(null, e.getMessage());
        }
        Test.stopTest();
    }

    @isTest
    static void testSaveExpenseLine() {
        Country__c country = [SELECT Id FROM Country__c LIMIT 1];
        State__c state = [SELECT Id FROM State__c LIMIT 1];
        District__c district = [SELECT Id FROM District__c LIMIT 1];
        Travel_Expense__c exp = createExpense(country.Id);
        Test.startTest();
        String lineId = TravelExpenseController.saveExpenseLine(
            exp.Id, 'EXP-001', 'Travel', 500, 'Indian Rupee',
            'G1 - GST IGST 18%', '10356',
            Date.newInstance(2026, 4, 1), Date.newInstance(2026, 4, 5),
            'Test description', 'Indore', '27AAPFU0939F1ZV',
            'INDORE', 'A', state.Id, district.Id
        );
        Test.stopTest();
        System.assertNotEquals(null, lineId);
        Travel_Expense_Line__c line = [SELECT Amount__c, Town_Name__c, Grade__c FROM Travel_Expense_Line__c WHERE Id = :lineId];
        System.assertEquals(500, line.Amount__c);
        System.assertEquals('INDORE', line.Town_Name__c);
        System.assertEquals('A', line.Grade__c);
    }

    @isTest
    static void testSaveExpenseLineException() {
        Test.startTest();
        try {
            TravelExpenseController.saveExpenseLine(
                'invalidId', 'EXP', 'Travel', 500, 'Indian Rupee',
                null, null, Date.newInstance(2026, 4, 1),
                Date.newInstance(2026, 4, 5), null, null, null,
                null, null, null, null
            );
            System.assert(false, 'Should have thrown');
        } catch (AuraHandledException e) {
            System.assertNotEquals(null, e.getMessage());
        }
        Test.stopTest();
    }

    @isTest
    static void testUpdateExpenseLine() {
        Country__c country = [SELECT Id FROM Country__c LIMIT 1];
        State__c state = [SELECT Id FROM State__c LIMIT 1];
        District__c district = [SELECT Id FROM District__c LIMIT 1];
        Travel_Expense__c exp = createExpense(country.Id);
        Travel_Expense_Line__c line = createLine(exp.Id);
        Test.startTest();
        TravelExpenseController.updateExpenseLine(
            line.Id, 'Flight', 1000, 'Indian Rupee',
            'G1 - GST IGST 18%', null,
            Date.newInstance(2026, 4, 1), Date.newInstance(2026, 4, 5),
            'Updated desc', 'Mumbai', null,
            'MUMBAI', 'B', state.Id, district.Id
        );
        Test.stopTest();
        Travel_Expense_Line__c updated = [SELECT Amount__c, Expense_Type__c, Town_Name__c FROM Travel_Expense_Line__c WHERE Id = :line.Id];
        System.assertEquals(1000, updated.Amount__c);
        System.assertEquals('Flight', updated.Expense_Type__c);
        System.assertEquals('MUMBAI', updated.Town_Name__c);
    }

    @isTest
    static void testDeleteExpenseLine() {
        Country__c country = [SELECT Id FROM Country__c LIMIT 1];
        Travel_Expense__c exp = createExpense(country.Id);
        Travel_Expense_Line__c line = createLine(exp.Id);
        Test.startTest();
        TravelExpenseController.deleteExpenseLine(line.Id);
        Test.stopTest();
        List<Travel_Expense_Line__c> lines = [SELECT Id FROM Travel_Expense_Line__c WHERE Id = :line.Id];
        System.assertEquals(0, lines.size());
    }

    @isTest
    static void testGetDraftExpense() {
        Country__c country = [SELECT Id FROM Country__c LIMIT 1];
        createExpense(country.Id);
        Test.startTest();
        Travel_Expense__c draft = TravelExpenseController.getDraftExpense();
        Test.stopTest();
        System.assertNotEquals(null, draft);
        System.assertEquals('Draft', draft.Status__c);
    }

    @isTest
    static void testGetDraftExpenseNone() {
        Test.startTest();
        Travel_Expense__c draft = TravelExpenseController.getDraftExpense();
        Test.stopTest();
        System.assertEquals(null, draft);
    }

    @isTest
    static void testSubmitSession() {
        Country__c country = [SELECT Id FROM Country__c LIMIT 1];
        Travel_Expense__c exp = createExpense(country.Id);
        Test.startTest();
        TravelExpenseController.submitSession(exp.Id);
        Test.stopTest();
        Travel_Expense__c updated = [SELECT Status__c FROM Travel_Expense__c WHERE Id = :exp.Id];
        System.assertEquals('Submitted', updated.Status__c);
    }

    @isTest
    static void testGetExpense() {
        Country__c country = [SELECT Id FROM Country__c LIMIT 1];
        Travel_Expense__c exp = createExpense(country.Id);
        Test.startTest();
        Travel_Expense__c result = TravelExpenseController.getExpense(exp.Id);
        Test.stopTest();
        System.assertEquals(exp.Id, result.Id);
        System.assertEquals('Indore', result.Location__c);
    }

    @isTest
    static void testGetExpenseLines() {
        Country__c country = [SELECT Id FROM Country__c LIMIT 1];
        Travel_Expense__c exp = createExpense(country.Id);
        createLine(exp.Id);
        Test.startTest();
        List<Travel_Expense_Line__c> lines = TravelExpenseController.getExpenseLines(exp.Id);
        Test.stopTest();
        System.assertEquals(1, lines.size());
    }

    @isTest
    static void testGetBillCounts() {
        Country__c country = [SELECT Id FROM Country__c LIMIT 1];
        Travel_Expense__c exp = createExpense(country.Id);
        Travel_Expense_Line__c line = createLine(exp.Id);
        ContentVersion cv = new ContentVersion(
            Title = 'test.pdf', PathOnClient = 'test.pdf',
            VersionData = Blob.valueOf('test'),
            FirstPublishLocationId = line.Id,
            ContentLocation = 'S'
        );
        insert cv;
        Test.startTest();
        Map<String, Integer> counts = TravelExpenseController.getBillCounts(exp.Id);
        Test.stopTest();
        System.assertEquals(1, counts.get(line.Id));
    }

    @isTest
    static void testGetBillCountsEmpty() {
        Country__c country = [SELECT Id FROM Country__c LIMIT 1];
        Travel_Expense__c exp = createExpense(country.Id);
        Test.startTest();
        Map<String, Integer> counts = TravelExpenseController.getBillCounts(exp.Id);
        Test.stopTest();
        System.assertEquals(0, counts.size());
    }

    @isTest
    static void testGetAttachments() {
        Country__c country = [SELECT Id FROM Country__c LIMIT 1];
        Travel_Expense__c exp = createExpense(country.Id);
        Travel_Expense_Line__c line = createLine(exp.Id);
        ContentVersion cv = new ContentVersion(
            Title = 'bill.pdf', PathOnClient = 'bill.pdf',
            VersionData = Blob.valueOf('test'),
            FirstPublishLocationId = line.Id,
            ContentLocation = 'S'
        );
        insert cv;
        Test.startTest();
        List<Map<String, String>> atts = TravelExpenseController.getAttachments(line.Id);
        Test.stopTest();
        System.assertEquals(1, atts.size());
        System.assertEquals('bill.pdf', atts[0].get('title'));
    }

    @isTest
    static void testDeleteAttachment() {
        Country__c country = [SELECT Id FROM Country__c LIMIT 1];
        Travel_Expense__c exp = createExpense(country.Id);
        Travel_Expense_Line__c line = createLine(exp.Id);
        ContentVersion cv = new ContentVersion(
            Title = 'bill.pdf', PathOnClient = 'bill.pdf',
            VersionData = Blob.valueOf('test'),
            FirstPublishLocationId = line.Id,
            ContentLocation = 'S'
        );
        insert cv;
        ContentVersion inserted = [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :cv.Id];
        Test.startTest();
        TravelExpenseController.deleteAttachment(inserted.ContentDocumentId);
        Test.stopTest();
        List<ContentDocument> docs = [SELECT Id FROM ContentDocument WHERE Id = :inserted.ContentDocumentId];
        System.assertEquals(0, docs.size());
    }

    @isTest
    static void testSaveBillAttachment() {
        Country__c country = [SELECT Id FROM Country__c LIMIT 1];
        Travel_Expense__c exp = createExpense(country.Id);
        String base64 = EncodingUtil.base64Encode(Blob.valueOf('Test Bill'));
        Test.startTest();
        TravelExpenseController.saveBillAttachment(exp.Id, 'test_bill.pdf', base64, 'application/pdf');
        Test.stopTest();
        List<ContentVersion> files = [SELECT Title FROM ContentVersion WHERE FirstPublishLocationId = :exp.Id];
        System.assertEquals(1, files.size());
        System.assertEquals('test_bill.pdf', files[0].Title);
    }

    @isTest
    static void testSaveBillAttachmentException() {
        Test.startTest();
        try {
            TravelExpenseController.saveBillAttachment('invalidId000', 'test.pdf', 'notbase64!!!', 'application/pdf');
            System.assert(false, 'Should have thrown');
        } catch (AuraHandledException e) {
            System.assertNotEquals(null, e.getMessage());
        }
        Test.stopTest();
    }

    @isTest
    static void testCheckExpenseLimitSuccess() {
        Test.setMock(HttpCalloutMock.class, new SAPLimitMock('success'));
        Test.startTest();
        String limitResult = TravelExpenseController.checkExpenseLimit(
            '2026-04-10', '2026-04-12', '1002 - Dearness Allowance', '11779'
        );
        Test.stopTest();
        System.assertEquals('2300.00', limitResult);
    }

    @isTest
    static void testCheckExpenseLimitFalseStatus() {
        Test.setMock(HttpCalloutMock.class, new SAPLimitMock('false_status'));
        Test.startTest();
        String limitResult = TravelExpenseController.checkExpenseLimit(
            '2026-04-10', '2026-04-12', '1002 - Dearness Allowance', '11779'
        );
        Test.stopTest();
        System.assertEquals(null, limitResult);
    }

    @isTest
    static void testCheckExpenseLimitNoTehsil() {
        Test.startTest();
        String limitResult = TravelExpenseController.checkExpenseLimit(
            '2026-04-10', '2026-04-12', '1002 - Dearness Allowance', null
        );
        Test.stopTest();
        System.assertEquals(null, limitResult);
    }

    @isTest
    static void testCheckExpenseLimitApiFail() {
        Test.setMock(HttpCalloutMock.class, new SAPLimitMock('fail'));
        Test.startTest();
        String limitResult = TravelExpenseController.checkExpenseLimit(
            '2026-04-10', '2026-04-12', '1002 - Dearness Allowance', '11779'
        );
        Test.stopTest();
        System.assertEquals(null, limitResult);
    }
}
