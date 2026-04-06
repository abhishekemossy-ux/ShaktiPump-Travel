public with sharing class TravelExpenseController {

    // ─── Save Header + Lines together ───
    @AuraEnabled
    public static Map<String, String> saveTravelExpense(
        String startDateTime,
        String endDateTime,
        String countryId,
        String location,
        String costCenter,
        Boolean companyPaid,
        List<Travel_Expense_Line__c> lines
    ) {
        try {
            Travel_Expense__c header = new Travel_Expense__c(
                Start_Date_Time__c = DateTime.valueOf(startDateTime.replace('T', ' ') + ':00'),
                End_Date_Time__c   = DateTime.valueOf(endDateTime.replace('T', ' ') + ':00'),
                CountryR__c        = countryId,
                Location__c        = location,
                Cost_Center__c     = costCenter,
                Company_Paid__c    = companyPaid
            );
            insert header;

            for (Travel_Expense_Line__c line : lines) {
                line.Travel_Expense__c = header.Id;
            }
            upsert lines;

            // Return header Id + line sNo->Id map for bill uploads
            Map<String, String> result = new Map<String, String>();
            result.put('headerId', header.Id);
            for (Travel_Expense_Line__c line : lines) {
                result.put(line.Name, line.Id);
            }
            return result;

        } catch(Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
    }

    // ─── Get Countries from Country__c object ───
    @AuraEnabled(cacheable=true)
    public static List<Country__c> getCountries() {
        return [
            SELECT Id, Name, Show_Region__c
            FROM Country__c
            ORDER BY Name ASC
        ];
    }

    // ─── Get States by Country Id ───
    @AuraEnabled(cacheable=true)
    public static List<State__c> getStates(String countryId) {
        return [
            SELECT Id, Name, State_Code__c
            FROM State__c
            WHERE Country__c = :countryId
            ORDER BY Name ASC
        ];
    }

    // ─── Get Districts by State Id ───
    @AuraEnabled(cacheable=true)
    public static List<District__c> getDistricts(String stateId) {
        return [
            SELECT Id, Name, District_Code__c, State__c, State__r.Name
            FROM District__c
            WHERE State__c = :stateId
            ORDER BY Name ASC
        ];
    }

    // ─── Get Tehsils by District Id ───
    @AuraEnabled(cacheable=true)
    public static List<Tehsils__c> getTehsils(String districtId) {
        return [
            SELECT Id, Name, Region_Code__c, Grade__c, City_Name__c,
                   Tehsil_Code__c, District__r.Name, District__r.State__r.Name
            FROM Tehsils__c
            WHERE District__c = :districtId
            ORDER BY Name ASC
        ];
    }

    // ─── Save bill attachment linked to a record ───
    @AuraEnabled
    public static void saveBillAttachment(
        String recordId,
        String fileName,
        String base64Data,
        String contentType
    ) {
        try {
            ContentVersion cv = new ContentVersion(
                Title           = fileName,
                PathOnClient    = fileName,
                VersionData     = EncodingUtil.base64Decode(base64Data),
                FirstPublishLocationId = recordId,
                ContentLocation = 'S'
            );
            insert cv;
        } catch(Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
    }

    // ─── Get existing expense with lines ───
    @AuraEnabled(cacheable=true)
    public static Travel_Expense__c getExpense(String expenseId) {
        return [
            SELECT 
                Id, Name,
                Start_Date_Time__c,
                End_Date_Time__c,
                CountryR__c,
                Location__c,
                Cost_Center__c,
                Company_Paid__c
            FROM Travel_Expense__c
            WHERE Id = :expenseId
            LIMIT 1
        ];
    }

    // ─── Get lines for an expense ───
    @AuraEnabled(cacheable=true)
    public static List<Travel_Expense_Line__c> getExpenseLines(
        String expenseId
    ) {
        return [
            SELECT
                Id, Name,
                Expense_Type__c,
                Amount__c,
                Currency__c,
                Tax_Code__c,
                Region_Code__c,
                From_Date__c,
                To_Date__c,
                Description__c,
                Location__c,
                GSTIN_No__c,
                Has_Error__c,
                SAP_Error_Message__c
            FROM Travel_Expense_Line__c
            WHERE Travel_Expense__c = :expenseId
            ORDER BY Name ASC
        ];
    }
}
