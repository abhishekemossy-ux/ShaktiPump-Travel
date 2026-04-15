public with sharing class TravelExpenseController {

    // ─── Save Header + Lines together ───
    @AuraEnabled
    public static Map<String, String> saveTravelExpense(
        String expenseId,
        String startDateTime,
        String endDateTime,
        String countryId,
        String location,
        String costCenter,
        Boolean companyPaid,
        String status,
        List<Travel_Expense_Line__c> lines
    ) {
        try {
            Travel_Expense__c header = new Travel_Expense__c(
                Start_Date_Time__c = DateTime.valueOf(startDateTime.replace('T', ' ') + ':00'),
                End_Date_Time__c   = DateTime.valueOf(endDateTime.replace('T', ' ') + ':00'),
                CountryR__c        = countryId,
                Location__c        = location,
                Cost_Center__c     = costCenter,
                Company_Paid__c    = companyPaid,
                Status__c          = status
            );

            if (String.isNotBlank(expenseId)) {
                header.Id = expenseId;
                update header;
            } else {
                insert header;
            }
            header = [SELECT Id, Name FROM Travel_Expense__c WHERE Id = :header.Id LIMIT 1];

            for (Travel_Expense_Line__c line : lines) {
                if (line.Id == null) {
                    line.Travel_Expense__c = header.Id;
                }
            }
            if (!lines.isEmpty()) {
                upsert lines;
            }

            Map<String, String> result = new Map<String, String>();
            result.put('headerId', header.Id);
            result.put('headerName', header.Name);
            for (Travel_Expense_Line__c line : lines) {
                result.put(line.Name, line.Id);
            }
            return result;

        } catch(Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
    }

    // ─── Save single expense line immediately ───
    @AuraEnabled
    public static String saveExpenseLine(
        String expenseId,
        String expenseName,
        String expenseType,
        Decimal amount,
        String currencyCode,
        String taxCode,
        String regionCode,
        Date fromDate,
        Date toDate,
        String description,
        String location,
        String gstinNo
    ) {
        try {
            String lineName = expenseType + ' - ' + String.valueOf(amount.intValue());
            if (lineName.length() > 80) lineName = lineName.substring(0, 80);

            Travel_Expense_Line__c line = new Travel_Expense_Line__c(
                Name              = lineName,
                Travel_Expense__c = (Id)expenseId,
                Expense_Type__c   = expenseType,
                Amount__c         = amount,
                Currency__c       = currencyCode,
                Tax_Code__c       = taxCode,
                Region_Code__c    = regionCode,
                From_Date__c      = fromDate,
                To_Date__c        = toDate,
                Description__c    = String.isNotBlank(description) ? description : lineName,
                Location__c       = location,
                GSTIN_No__c       = gstinNo
            );
            insert line;
            return line.Id;
        } catch(Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
    }

    // ─── Update single expense line ───
    @AuraEnabled
    public static void updateExpenseLine(
        String lineId,
        String expenseType,
        Decimal amount,
        String currencyCode,
        String taxCode,
        String regionCode,
        Date fromDate,
        Date toDate,
        String description,
        String location,
        String gstinNo
    ) {
        try {
            String updatedName = expenseType + ' - ' + String.valueOf(amount.intValue());
            if (updatedName.length() > 80) updatedName = updatedName.substring(0, 80);
            update new Travel_Expense_Line__c(
                Id              = (Id)lineId,
                Name            = updatedName,
                Expense_Type__c = expenseType,
                Amount__c       = amount,
                Currency__c     = currencyCode,
                Tax_Code__c     = taxCode,
                Region_Code__c  = regionCode,
                From_Date__c    = fromDate,
                To_Date__c      = toDate,
                Description__c  = description,
                Location__c     = location,
                GSTIN_No__c     = gstinNo
            );
        } catch(Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
    }

    // ─── Delete single expense line ───
    @AuraEnabled
    public static void deleteExpenseLine(String lineId) {
        try {
            delete new Travel_Expense_Line__c(Id = (Id)lineId);
        } catch(Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
    }

    // ─── Get current user's Draft expense (non-cacheable for fresh data after submit) ───
    @AuraEnabled
    public static Travel_Expense__c getDraftExpense() {
        List<Travel_Expense__c> drafts = [
            SELECT Id, Name, Start_Date_Time__c, End_Date_Time__c,
                   CountryR__c, Location__c, Cost_Center__c,
                   Company_Paid__c, Status__c
            FROM Travel_Expense__c
            WHERE CreatedById = :UserInfo.getUserId()
            AND Status__c = 'Draft'
            ORDER BY CreatedDate DESC
            LIMIT 1
        ];
        return drafts.isEmpty() ? null : drafts[0];
    }

    // ─── Submit session ───
    @AuraEnabled
    public static void submitSession(String expenseId) {
        try {
            update new Travel_Expense__c(
                Id        = expenseId,
                Status__c = 'Submitted'
            );
        } catch(Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
    }

    // ─── Get Countries ───
    @AuraEnabled(cacheable=true)
    public static List<Country__c> getCountries() {
        return [
            SELECT Id, Name, Show_Region__c
            FROM Country__c
            ORDER BY Name ASC
        ];
    }

    // ─── Get States by Country ───
    @AuraEnabled(cacheable=true)
    public static List<State__c> getStates(String countryId) {
        return [
            SELECT Id, Name, State_Code__c
            FROM State__c
            WHERE Country__c = :countryId
            ORDER BY Name ASC
        ];
    }

    // ─── Get Districts by State ───
    @AuraEnabled(cacheable=true)
    public static List<District__c> getDistricts(String stateId) {
        return [
            SELECT Id, Name, District_Code__c, State__c, State__r.Name
            FROM District__c
            WHERE State__c = :stateId
            ORDER BY Name ASC
        ];
    }

    // ─── Get Tehsils by District ───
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

    // ─── Get bill attachment counts for all lines of an expense ───
    @AuraEnabled
    public static Map<String, Integer> getBillCounts(String expenseId) {
        Map<String, Integer> counts = new Map<String, Integer>();
        List<Travel_Expense_Line__c> lines = [
            SELECT Id FROM Travel_Expense_Line__c WHERE Travel_Expense__c = :expenseId
        ];
        if (lines.isEmpty()) return counts;
        Set<Id> lineIds = new Map<Id, Travel_Expense_Line__c>(lines).keySet();
        for (ContentDocumentLink cdl : [
            SELECT LinkedEntityId FROM ContentDocumentLink WHERE LinkedEntityId IN :lineIds
        ]) {
            String lid = (String) cdl.LinkedEntityId;
            counts.put(lid, (counts.containsKey(lid) ? counts.get(lid) : 0) + 1);
        }
        return counts;
    }

    // ─── Get attachments for a single line ───
    @AuraEnabled
    public static List<Map<String, String>> getAttachments(String lineId) {
        List<Map<String, String>> result = new List<Map<String, String>>();
        for (ContentDocumentLink cdl : [
            SELECT ContentDocumentId, ContentDocument.Title, ContentDocument.FileExtension,
                   ContentDocument.ContentSize
            FROM ContentDocumentLink
            WHERE LinkedEntityId = :lineId
            ORDER BY ContentDocument.CreatedDate ASC
        ]) {
            result.add(new Map<String, String>{
                'id'    => (String) cdl.ContentDocumentId,
                'title' => cdl.ContentDocument.Title,
                'ext'   => cdl.ContentDocument.FileExtension
            });
        }
        return result;
    }

    // ─── Delete a single attachment ───
    @AuraEnabled
    public static void deleteAttachment(String contentDocumentId) {
        try {
            delete new ContentDocument(Id = (Id) contentDocumentId);
        } catch (Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
    }

    // ─── Save bill attachment ───
    @AuraEnabled
    public static void saveBillAttachment(
        String recordId,
        String fileName,
        String base64Data,
        String contentType
    ) {
        try {
            ContentVersion cv = new ContentVersion(
                Title                  = fileName,
                PathOnClient           = fileName,
                VersionData            = EncodingUtil.base64Decode(base64Data),
                FirstPublishLocationId = recordId,
                ContentLocation        = 'S'
            );
            insert cv;
        } catch(Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
    }

    // ─── Get existing expense ───
    @AuraEnabled(cacheable=true)
    public static Travel_Expense__c getExpense(String expenseId) {
        return [
            SELECT Id, Name, Start_Date_Time__c, End_Date_Time__c,
                   CountryR__c, Location__c, Cost_Center__c,
                   Company_Paid__c, Status__c
            FROM Travel_Expense__c
            WHERE Id = :expenseId
            LIMIT 1
        ];
    }

    // ─── Get lines for an expense ───
    @AuraEnabled
    public static List<Travel_Expense_Line__c> getExpenseLines(String expenseId) {
        return [
            SELECT Id, Name, Expense_Type__c, Amount__c, Currency__c,
                   Tax_Code__c, Region_Code__c, From_Date__c, To_Date__c,
                   Description__c, Location__c, GSTIN_No__c,
                   Has_Error__c, SAP_Error_Message__c
            FROM Travel_Expense_Line__c
            WHERE Travel_Expense__c = :expenseId
            ORDER BY Name ASC
        ];
    }
}
