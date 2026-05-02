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
        String gstinNo,
        String townName,
        String grade,
        String stateId,
        String districtId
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
                GSTIN_No__c       = gstinNo,
                Town_Name__c      = townName,
                Grade__c          = grade,
                State_Id__c       = stateId,
                District_Id__c    = districtId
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
        String gstinNo,
        String townName,
        String grade,
        String stateId,
        String districtId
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
                GSTIN_No__c     = gstinNo,
                Town_Name__c    = townName,
                Grade__c        = grade,
                State_Id__c     = stateId,
                District_Id__c  = districtId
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
            AND CreatedBy.Name != 'PNO Integration'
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

    // ─── Get Tehsils from SAP by District ───
    @AuraEnabled
    public static List<Map<String, String>> getTehsilsFromSAP(String districtId) {
        try {
            District__c dist = [
                SELECT Id, District_Code__c, State__r.Region_State__c
                FROM District__c
                WHERE Id = :districtId
                LIMIT 1
            ];
            String stateCode    = dist.State__r.Region_State__c;
            String districtCode = dist.District_Code__c.substringAfterLast('-');

            String sapEndpoint = 'https://spprdsrvr1.shaktipumps.com:8423/sap/bc/bsp/sap/zsf_apis/tehsil_details.htm';
            System.debug('SAP Tehsil URL: ' + sapEndpoint);
            System.debug('stateCode: ' + stateCode + ' | districtCode: ' + districtCode);

            HttpRequest req = new HttpRequest();
            req.setEndpoint(sapEndpoint);
            req.setMethod('POST');
            req.setHeader('Content-Type', 'application/json');
            req.setHeader('Cookie', 'sap-appcontext=c2FwLXNlc3Npb25pZD1TSUQlM2FBTk9OJTNhc3BwcmRzcnZyMV9TNFBfMDAlM2FZRzBOSFVySENlbmg5dTZ4LVJzREIyXzNuOHQ2OExpQk1BZGc0QVhDLUFUVA%3d%3d; sap-usercontext=sap-client=900');
            req.setTimeout(30000);
            req.setBody('[{"state":"' + stateCode + '","city":"' + districtCode + '"}]');
            
            HttpResponse res = new Http().send(req);
            System.debug('SAP Response Code: ' + res.getStatusCode());
            System.debug('SAP Response Body: ' + res.getBody());
            if (res.getStatusCode() != 200) {
                throw new AuraHandledException('SAP API failed (' + res.getStatusCode() + '): ' + res.getBody());
            }

            Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
            List<Object> records = (List<Object>) body.get('response');

            List<Map<String, String>> result = new List<Map<String, String>>();
            if (records != null) {
                for (Object obj : records) {
                    Map<String, Object> rec = (Map<String, Object>) obj;
                    result.add(new Map<String, String>{
                        'tehsil'     => String.valueOf(rec.get('tehsil')),
                        'tehsilText' => String.valueOf(rec.get('tehsilText')),
                        'grd'        => String.valueOf(rec.get('grd')),
                        'pincode'    => String.valueOf(rec.get('pincode')),
                        'regio'      => String.valueOf(rec.get('regio')),
                        'district'   => String.valueOf(rec.get('district'))
                    });
                }
            }
            return result;
        } catch (AuraHandledException e) {
            throw e;
        } catch (Exception e) {
            throw new AuraHandledException('getTehsilsFromSAP error: ' + e.getMessage());
        }
    }

    // ─── Check Expense Limit from SAP ───
    @AuraEnabled
    public static String checkExpenseLimit(
        String fromDate,
        String toDate,
        String expenseType,
        String tehsil
    ) {
        try {
            User u = [SELECT EMP_ID__c FROM User WHERE Id = :UserInfo.getUserId() LIMIT 1];
            System.debug('=== checkExpenseLimit ===');
            System.debug('EMP_ID__c: ' + u.EMP_ID__c);
            System.debug('fromDate: ' + fromDate);
            System.debug('toDate: ' + toDate);
            System.debug('expenseType raw: ' + expenseType);
            System.debug('tehsil: ' + tehsil);

            if (String.isBlank(u.EMP_ID__c) || String.isBlank(tehsil)) {
                System.debug('Skipping limit check — missing EMP_ID or tehsil');
                return null;
            }

            String sapCode     = u.EMP_ID__c;
            String fromDateSAP = fromDate.replace('-', '');
            String toDateSAP   = toDate.replace('-', '');
            String expCode     = expenseType.substring(0, 4).trim();

            System.debug('sapCode: ' + sapCode);
            System.debug('fromDateSAP: ' + fromDateSAP);
            System.debug('toDateSAP: ' + toDateSAP);
            System.debug('expCode: ' + expCode);

            String requestBody = '[{"sap_code":"' + sapCode + '","from_date":"' + fromDateSAP + '","to_date":"' + toDateSAP + '","expense_type":"' + expCode + '","tehsil":"' + tehsil + '"}]';
            System.debug('SAP Request Body: ' + requestBody);

            HttpRequest req = new HttpRequest();
            req.setEndpoint('https://spprdsrvr1.shaktipumps.com:8423/sap/bc/bsp/sap/zsf_apis/travel_expense_limit.htm');
            req.setMethod('POST');
            req.setHeader('Content-Type', 'application/json');
            req.setHeader('Cookie', 'sap-appcontext=c2FwLXNlc3Npb25pZD1TSUQlM2FBTk9OJTNhc3BwcmRzcnZyMV9TNFBfMDAlM2FZRzBOSFVySENlbmg5dTZ4LVJzREIyXzNuOHQ2OExpQk1BZGc0QVhDLUFUVA%3d%3d; sap-usercontext=sap-client=900');
            req.setTimeout(30000);
            req.setBody(requestBody);

            HttpResponse res = new Http().send(req);
            System.debug('SAP Limit Response Code: ' + res.getStatusCode());
            System.debug('SAP Limit Response Body: ' + res.getBody());

            if (res.getStatusCode() != 200) return null;

            Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
            String status = String.valueOf(body.get('status')).replaceAll('\'', '').trim();
            System.debug('SAP status: ' + status);

            if (status != 'True') return null;

            String limitVal = String.valueOf(body.get('response')).replaceAll('\'', '').trim();
            System.debug('SAP limitVal: ' + limitVal);
            return limitVal.replaceAll('[^0-9.]', '');
        } catch (Exception e) {
            System.debug('checkExpenseLimit error: ' + e.getMessage());
            return null;
        }
    }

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
                   Town_Name__c, Grade__c, State_Id__c, District_Id__c,
                   Has_Error__c, SAP_Error_Message__c
            FROM Travel_Expense_Line__c
            WHERE Travel_Expense__c = :expenseId
            ORDER BY Name ASC
        ];
    }
}
