public with sharing class TravelExpenseController {

    // ─── Save Header + Lines together ───
    @AuraEnabled
    public static String saveTravelExpense(
        Travel_Expense__c header,
        List<Travel_Expense_Line__c> lines
    ) {
        try {
            // Save header first
            upsert header;

            // Link all lines to header
            for(Travel_Expense_Line__c line : lines) {
                line.Travel_Expense__c = header.Id;
            }

            // Save all lines
            upsert lines;

            return header.Id;

        } catch(Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
    }

    // ─── Get distinct Countries ───
    @AuraEnabled(cacheable=true)
    public static List<String> getCountries() {
        Set<String> countries = new Set<String>();
        for(Travel_Location_Master__c loc : [
            SELECT Country_Code__c 
            FROM Travel_Location_Master__c
        ]) {
            countries.add(loc.Country_Code__c);
        }
        return new List<String>(countries);
    }

    // ─── Get distinct States by Country ───
    @AuraEnabled(cacheable=true)
    public static List<String> getStates(String countryCode) {
        Set<String> states = new Set<String>();
        for(Travel_Location_Master__c loc : [
            SELECT State_Name__c 
            FROM Travel_Location_Master__c
            WHERE Country_Code__c = :countryCode
        ]) {
            states.add(loc.State_Name__c);
        }
        return new List<String>(states);
    }

    // ─── Get distinct Cities by Country + State ───
    @AuraEnabled(cacheable=true)
    public static List<String> getCities(
        String countryCode, 
        String stateName
    ) {
        Set<String> cities = new Set<String>();
        for(Travel_Location_Master__c loc : [
            SELECT City_Name__c 
            FROM Travel_Location_Master__c
            WHERE Country_Code__c = :countryCode
            AND State_Name__c = :stateName
        ]) {
            cities.add(loc.City_Name__c);
        }
        return new List<String>(cities);
    }

    // ─── Get filtered Location rows for table ───
    @AuraEnabled(cacheable=true)
    public static List<Travel_Location_Master__c> getLocations(
        String countryCode,
        String stateName,
        String cityName
    ) {
        return [
            SELECT 
                Region_Code__c,
                Town_Name__c,
                State_Code__c,
                State_Name__c,
                City_Code__c,
                City_Name__c,
                Grade__c
            FROM Travel_Location_Master__c
            WHERE Country_Code__c = :countryCode
            AND State_Name__c = :stateName
            AND City_Name__c = :cityName
            ORDER BY Town_Name__c ASC
        ];
    }

    // ─── Get existing expense with lines ───
    @AuraEnabled(cacheable=true)
    public static Travel_Expense__c getExpense(String expenseId) {
        return [
            SELECT 
                Id, Name,
                Start_Date_Time__c,
                End_Date_Time__c,
                Country__c,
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
