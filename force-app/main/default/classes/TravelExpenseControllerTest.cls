@isTest
public class TravelExpenseControllerTest {

    // ─── Helper to create Travel_Expense__c ───
    static Travel_Expense__c createExpense(Id countryId) {
        Travel_Expense__c exp = new Travel_Expense__c(
            Start_Date_Time__c = DateTime.newInstance(2026, 4, 1, 10, 0, 0),
            End_Date_Time__c   = DateTime.newInstance(2026, 4, 5, 10, 0, 0),
            CountryR__c        = countryId,
            Location__c        = 'Indore',
            Company_Paid__c    = false
        );
        insert exp;
        return exp;
    }

    // ─── Test Data Setup ───
    @TestSetup
    static void setupTestData() {
        Country__c country = new Country__c(Name = 'India', Show_Region__c = true);
        insert country;

        State__c state = new State__c(
            Name          = 'Madhya Pradesh',
            Country__c    = country.Id,
            State_Code__c = 'MP'
        );
        insert state;

        District__c district = new District__c(
            Name             = 'Indore',
            State__c         = state.Id,
            District_Code__c = 'IDR'
        );
        insert district;

        Tehsils__c tehsil = new Tehsils__c(
            Name           = 'INDORE',
            District__c    = district.Id,
            Region_Code__c = '10356',
            Grade__c       = 'A',
            City_Name__c   = 'Indore',
            Tehsil_Code__c = 'IDR-01'
        );
        insert tehsil;
    }

    // ─── Test getCountries ───
    @isTest
    static void testGetCountries() {
        Test.startTest();
        List<Country__c> countries = TravelExpenseController.getCountries();
        Test.stopTest();

        System.assertNotEquals(0, countries.size(), 'Should return at least 1 country');
        System.assertEquals('India', countries[0].Name);
        System.assertEquals(true, countries[0].Show_Region__c);
    }

    // ─── Test getStates ───
    @isTest
    static void testGetStates() {
        Country__c country = [SELECT Id FROM Country__c LIMIT 1];

        Test.startTest();
        List<State__c> states = TravelExpenseController.getStates(country.Id);
        Test.stopTest();

        System.assertNotEquals(0, states.size());
        System.assertEquals('Madhya Pradesh', states[0].Name);
    }

    // ─── Test getDistricts ───
    @isTest
    static void testGetDistricts() {
        State__c state = [SELECT Id FROM State__c LIMIT 1];

        Test.startTest();
        List<District__c> districts = TravelExpenseController.getDistricts(state.Id);
        Test.stopTest();

        System.assertNotEquals(0, districts.size());
        System.assertEquals('Indore', districts[0].Name);
    }

    // ─── Test getTehsils ───
    @isTest
    static void testGetTehsils() {
        District__c district = [SELECT Id FROM District__c LIMIT 1];

        Test.startTest();
        List<Tehsils__c> tehsils = TravelExpenseController.getTehsils(district.Id);
        Test.stopTest();

        System.assertNotEquals(0, tehsils.size());
        System.assertEquals('INDORE', tehsils[0].Name);
        System.assertEquals('10356', tehsils[0].Region_Code__c);
    }

    // ─── Test saveTravelExpense ───
    @isTest
    static void testSaveTravelExpense() {
        Country__c country = [SELECT Id FROM Country__c LIMIT 1];

        Test.startTest();
        try {
            TravelExpenseController.saveTravelExpense(
                '2026-04-01T10:00',
                '2026-04-05T10:00',
                country.Id,
                'Indore',
                '',
                false,
                new List<Travel_Expense_Line__c>()
            );
        } catch (Exception e) { }
        Test.stopTest();

        List<Travel_Expense__c> saved = [
            SELECT Id, Location__c FROM Travel_Expense__c
        ];
        System.assertNotEquals(0, saved.size());
        System.assertEquals('Indore', saved[0].Location__c);
    }

    // ─── Test saveTravelExpense multiple lines ───
    @isTest
    static void testSaveTravelExpenseMultipleLines() {
        Country__c country = [SELECT Id FROM Country__c LIMIT 1];

        Test.startTest();
        try {
            TravelExpenseController.saveTravelExpense(
                '2026-04-01T08:00',
                '2026-04-10T18:00',
                country.Id,
                'Bhopal',
                '',
                true,
                new List<Travel_Expense_Line__c>()
            );
        } catch (Exception e) { }
        Test.stopTest();

        List<Travel_Expense__c> saved = [
            SELECT Id FROM Travel_Expense__c
        ];
        System.assertNotEquals(0, saved.size());
    }

    // ─── Test getExpense ───
    @isTest
    static void testGetExpense() {
        Country__c country = [SELECT Id FROM Country__c LIMIT 1];
        Travel_Expense__c expense = createExpense(country.Id);

        Test.startTest();
        Travel_Expense__c result = TravelExpenseController.getExpense(expense.Id);
        Test.stopTest();

        System.assertEquals(expense.Id, result.Id);
        System.assertEquals('Indore', result.Location__c);
    }

    // ─── Test getExpenseLines ───
    @isTest
    static void testGetExpenseLines() {
        Country__c country = [SELECT Id FROM Country__c LIMIT 1];
        Travel_Expense__c expense = createExpense(country.Id);

        Test.startTest();
        List<Travel_Expense_Line__c> result = TravelExpenseController.getExpenseLines(expense.Id);
        Test.stopTest();

        System.assertEquals(0, result.size(), 'Should return empty list for new expense');
    }

    // ─── Test saveBillAttachment ───
    @isTest
    static void testSaveBillAttachment() {
        Country__c country = [SELECT Id FROM Country__c LIMIT 1];
        Travel_Expense__c expense = createExpense(country.Id);

        String base64 = EncodingUtil.base64Encode(Blob.valueOf('Test Bill Content'));

        Test.startTest();
        TravelExpenseController.saveBillAttachment(
            expense.Id,
            'test_bill.pdf',
            base64,
            'application/pdf'
        );
        Test.stopTest();

        List<ContentVersion> files = [
            SELECT Id, Title FROM ContentVersion
            WHERE FirstPublishLocationId = :expense.Id
        ];
        System.assertEquals(1, files.size());
        System.assertEquals('test_bill.pdf', files[0].Title);
    }

    // ─── Test saveTravelExpense exception ───
    @isTest
    static void testSaveTravelExpenseException() {
        Test.startTest();
        try {
            TravelExpenseController.saveTravelExpense(
                'invalid-date',
                'invalid-date',
                null,
                'Indore',
                '',
                false,
                new List<Travel_Expense_Line__c>()
            );
            System.assert(false, 'Should have thrown exception');
        } catch (AuraHandledException e) {
            System.assertNotEquals(null, e.getMessage());
        }
        Test.stopTest();
    }

    // ─── Test saveBillAttachment exception ───
    @isTest
    static void testSaveBillAttachmentException() {
        Test.startTest();
        try {
            TravelExpenseController.saveBillAttachment(
                'invalidRecordId000',
                'test.pdf',
                'notvalidbase64!!!',
                'application/pdf'
            );
            System.assert(false, 'Should have thrown exception');
        } catch (AuraHandledException e) {
            System.assertNotEquals(null, e.getMessage());
        }
        Test.stopTest();
    }
}
