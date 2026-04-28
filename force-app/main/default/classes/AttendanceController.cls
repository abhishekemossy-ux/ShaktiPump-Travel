public class AttendanceController {
    
    //get RecordTypeName
    public static string getRecordTypeName(string recordtypeId){
        return [Select Id, DeveloperName from RecordType where Id =: recordtypeId limit 1].DeveloperName;
    }
    
    
    // Ride Block Add by anshul //  
    
    @AuraEnabled
    public static void insertOrUpdateRide(String odometer, String modeoftravel, String base64Data,string startRideTime) {
        String userId = UserInfo.getUserId();
        String publicUrl;
        Date today = Date.today();
        Attendance_Logs__c punch;
        List<Attendance_Logs__c> existingRecords = [
            SELECT Id, Odometer_reading_In_KM_Checkin__c
            FROM Attendance_Logs__c
            WHERE OwnerId = :userId AND Date__c = :today
            LIMIT 1
        ];
        
        if (!existingRecords.isEmpty()) {
            punch = existingRecords[0];
            punch.Odometer_reading_In_KM_Checkin__c = String.valueOf(odometer);
            punch.Mode_of_Travel__c = modeoftravel;
            punch.Start_Ride_Time__c=system.now();
            update punch;
        } else {
            punch = new Attendance_Logs__c();
            punch.OwnerId = userId;
            punch.User__c = userId;
            punch.Odometer_reading_In_KM_Checkin__c = String.valueOf(odometer);
            punch.Status__c = 'Present';
            punch.Date__c = today;
            punch.Mode_of_Travel__c = modeoftravel;
            punch.Start_Ride_Time__c=system.now();
            insert punch;
        }
        
        // Handle image if base64 data is provided
        if (String.isNotBlank(base64Data)) {
            Blob imageBlob = EncodingUtil.base64Decode(base64Data);
            
            // Create ContentVersion
            ContentVersion contentVersion = new ContentVersion();
            contentVersion.VersionData = imageBlob;
            //contentVersion.Title = UserInfo.getName() + ' - Check In - ' + today;
            contentVersion.Title = 'Check In';
            contentVersion.PathOnClient = 'CapturedImage.jpeg';
            insert contentVersion;
            
            // Fetch ContentDocumentId
            ContentVersion contentVersionResult = [
                SELECT ContentDocumentId
                FROM ContentVersion
                WHERE Id = :contentVersion.Id
                LIMIT 1
            ];
            
            // Link image to Attendance Log record
            ContentDocumentLink contentDocumentLink = new ContentDocumentLink();
            contentDocumentLink.ContentDocumentId = contentVersionResult.ContentDocumentId;
            contentDocumentLink.LinkedEntityId = punch.Id;
            contentDocumentLink.ShareType = 'V';
            contentDocumentLink.Visibility = 'AllUsers';
            insert contentDocumentLink;
            
            // Create Public URL (optional)
            ContentDistribution cd = new ContentDistribution();
            cd.ContentVersionId = contentVersion.Id;
            cd.Name = 'Attendance Image Public Link';
            cd.PreferencesAllowViewInBrowser = true;
            cd.PreferencesLinkLatestVersion = true;
            insert cd;
            
            publicUrl = [SELECT DistributionPublicUrl FROM ContentDistribution WHERE Id = :cd.Id].DistributionPublicUrl;
            System.debug('publicUrl : ' + publicUrl);
            
            // Update Attendance Log with image URL
            punch.Check_In_Image_Url__c = publicUrl;
            update punch;
        }
    }
    
    
    @AuraEnabled
    public static String endOrUpdateRide(String odometer , String base64Data) {
        String userId = UserInfo.getUserId();
        Date today = Date.today();
        String publicUrl; 
        List<Attendance_Logs__c> existingRecords = [
            SELECT Id, Odometer_reading_In_KM_Checkin__c
            FROM Attendance_Logs__c
            WHERE OwnerId = :userId AND Date__c = :today
            LIMIT 1
        ];
        
        
        List<Event> eventList= [select id,Owner.Name,Check_In_Time_Event__c,OwnerId , 
                                Check_Out_Time_Event__c,Contact__c,Contact__r.name   
                                from Event where CreatedDate =TODAY  and  Check_Out_Time_Event__c = null 
                                and Check_In_Time_Event__c != null  and OwnerId = :userId ];
        
        if (!existingRecords.isEmpty()) {
            Attendance_Logs__c existing = existingRecords[0];
            existing.Odometer_reading_In_Km__c = String.valueOf(odometer);
            existing.End_Ride_Time__c=system.now();
            
            update existing;
        }
        // Handle image if base64 data is provided
        if (String.isNotBlank(base64Data)) {
            Blob imageBlob = EncodingUtil.base64Decode(base64Data); 
            // Create ContentVersion
            ContentVersion contentVersion = new ContentVersion();
            contentVersion.VersionData = imageBlob;
            //contentVersion.Title = UserInfo.getName() + ' - Check Out - ' + today;
            contentVersion.Title = 'Check Out';
            contentVersion.PathOnClient = 'CapturedImage.jpeg';
            insert contentVersion;
            
            // Fetch ContentDocumentId
            ContentVersion contentVersionResult = [
                SELECT ContentDocumentId
                FROM ContentVersion
                WHERE Id = :contentVersion.Id
                LIMIT 1
            ];
            
            // Link image to Attendance Log record
            ContentDocumentLink contentDocumentLink = new ContentDocumentLink();
            contentDocumentLink.ContentDocumentId = contentVersionResult.ContentDocumentId;
            contentDocumentLink.LinkedEntityId = existingRecords[0].Id;
            contentDocumentLink.ShareType = 'V';
            contentDocumentLink.Visibility = 'AllUsers';
            insert contentDocumentLink;
            
            // Create Public URL (optional)
            ContentDistribution cd = new ContentDistribution();
            cd.ContentVersionId = contentVersion.Id;
            cd.Name = 'Attendance Image Public Link';
            cd.PreferencesAllowViewInBrowser = true;
            cd.PreferencesLinkLatestVersion = true;
            insert cd;
            
            publicUrl = [SELECT DistributionPublicUrl FROM ContentDistribution WHERE Id = :cd.Id].DistributionPublicUrl;
            System.debug('publicUrl : ' + publicUrl);
            
            // Update Attendance Log with image URL
            existingRecords[0].Check_Out_Image_Url__c = publicUrl;
            update existingRecords;
        }
        if (!eventList.isEmpty()) {
            return eventList[0].Id;
        }
        return null;
    }
    // End Ride Block
    
    
    // change 
    @AuraEnabled
    public static string insertCurrentLocation(Map<String, Object> geoLocationMap, String status, String odometerReading, String base64Data) {
        System.debug('geoLocationMap: ' + geoLocationMap);
        System.debug('odometerReading: ' + odometerReading);
        
        try {
            String publicUrl = '';
            String userId = UserInfo.getUserId();
            Date today = System.today();
            
            List<Attendance_Logs__c> puncInList = [
                SELECT Id, Date__c, User__c, Odometer_reading_In_KM__c, Start_time__c, End_Time__c
                FROM Attendance_Logs__c
                WHERE User__c = :UserInfo.getUserId()
                AND Date__c = :System.today()
                AND Start_time__c != null
                //AND End_Time__c != null
                ORDER BY CreatedDate DESC
                LIMIT 1
            ];
            
            User u = [Select Id, UserName from User where Id =:UserInfo.getUserId()];
            
            // Check if record exists
            if (!puncInList.isEmpty()) {
                return 'Already';
            }
            
            Attendance_Logs__c punch;
            
            // Try to find today’s existing attendance log
            List<Attendance_Logs__c> existingList = [
                SELECT Id, Date__c, User__c, Odometer_reading_In_KM_Checkin__c, Start_time__c, End_Time__c
                FROM Attendance_Logs__c
                WHERE User__c = :userId AND Date__c = :today
                ORDER BY CreatedDate DESC
                LIMIT 1
            ];
            system.debug('existingList'+existingList);
            if (!existingList.isEmpty()) {
                punch = existingList[0]; // Update existing record
                if (punch.Start_time__c == null) {
                    punch.Start_time__c = System.now(); // Only if not already set
                }
            } else {
                // Insert new record
                punch = new Attendance_Logs__c();
                punch.Date__c = today;
                punch.Start_time__c = System.now();
                punch.Status__c = String.isNotBlank(status) ? status : 'Present';
                punch.Remark__c = 'On Time';
                punch.User__c = userId;
            }
            
            // Set location and odometer
            String latitude = String.valueOf(geoLocationMap.get('Latitude'));
            system.debug('Lat:'+latitude);
            String longitude = String.valueOf(geoLocationMap.get('Longitude'));
            system.debug('Long'+longitude);
            Map<String, String> addressMap = Eventgeolocationcontroller.getLocationAddressFromLatLong('AttendanceController', latitude, longitude);
            system.debug('addressMap'+addressMap);
            if (addressMap != null) {
                punch.Clock_in_Street__c = addressMap.get('street');
                punch.Clock_in_State__c = addressMap.get('state');
                punch.Clock_in_Locality__c = addressMap.get('locality');
                punch.Clock_in_City__c = addressMap.get('city');
                punch.Clock_in_Pincode__c = addressMap.get('pincode');
            }
            
            punch.In_latitude__c = latitude;
            punch.In_longitude__c = longitude;
            //punch.Odometer_reading_In_KM_Checkin__c = odometerReading;
            
            // Insert or update record
            if (punch.Id == null) {
                insert punch;
            } else {
                update punch;
            }
            
            // Auto-check out events
            List<Event> eventlistupdate = new List<Event>();
            List<Event> eventlist = [
                SELECT Id, Subject, maps_Route__r.maps__Date__c, Event_Status__c, What.Name, Who.Name,
                Check_Out_Time_Event__c, Check_In_Time_Event__c, ActivityDate
                FROM Event
                WHERE createddate < :System.Now()
                AND Check_Out_Time_Event__c = NULL
                AND Check_In_Time_Event__c != NULL
                AND OwnerId = :userId
            ];
            for (Event ts : eventlist) {
                ts.Event_Status__c = 'Completed';
                ts.Auto_checked__c = true;
                ts.Check_Out_Time_Event__c = (ts.maps_Route__r.maps__Date__c != null)
                    ? DateTime.newInstance(ts.maps_Route__r.maps__Date__c.year(), ts.maps_Route__r.maps__Date__c.month(), ts.maps_Route__r.maps__Date__c.day(), 23, 0, 0)
                    : System.Now();
                ts.Completion_Notes__c = 'Auto checked out by the system';
                eventlistupdate.add(ts);
            }
            if (!eventlistupdate.isEmpty()) update eventlistupdate;
            
            // Auto-check out tasks
            List<Task> tasklist = [
                SELECT Id, Subject, Status, What.Name, Who.Name, Check_Out_Time_Task__c, Check_In_Time_Task__c, ActivityDate
                FROM Task
                WHERE createddate < :System.Now()
                AND Check_Out_Time_Task__c = NULL
                AND Check_In_Time_Task__c != NULL
                AND Status = 'Open'
                AND OwnerId = :userId
            ];
            for (Task ts : tasklist) {
                ts.Status = 'Completed';
                ts.Auto_checked_out_by_Clockin__c = true;
            }
            if (!tasklist.isEmpty()) update tasklist;
            
            // 📸 Handle image if provided
            if (String.isNotBlank(base64Data)) {
                Blob imageBlob = EncodingUtil.base64Decode(base64Data);
                
                ContentVersion contentVersion = new ContentVersion();
                contentVersion.VersionData = imageBlob;
                contentVersion.Title =  'Check In';
                contentVersion.PathOnClient = 'CapturedImage.jpeg';
                insert contentVersion;
                
                ContentVersion contentVersionResult = [
                    SELECT ContentDocumentId
                    FROM ContentVersion
                    WHERE Id = :contentVersion.Id
                    LIMIT 1
                ];
                ContentDocumentLink contentDocumentLink = new ContentDocumentLink();
                contentDocumentLink.ContentDocumentId = contentVersionResult.ContentDocumentId;
                contentDocumentLink.LinkedEntityId = punch.Id;
                contentDocumentLink.ShareType = 'V';
                contentDocumentLink.Visibility = 'AllUsers';
                insert contentDocumentLink;
                
                ContentDistribution cd = new ContentDistribution();
                cd.ContentVersionId = contentVersion.Id;
                cd.Name = 'My Public Link';
                cd.PreferencesAllowViewInBrowser = true;
                cd.PreferencesLinkLatestVersion = true;
                insert cd;
                
                publicUrl = [
                    SELECT DistributionPublicUrl
                    FROM ContentDistribution
                    WHERE Id = :cd.Id
                    LIMIT 1
                ].DistributionPublicUrl;
                
                punch.Check_In_Image_Url__c = publicUrl;
                update punch;
            }
            
            return 'success';
        } catch (Exception e) {
            System.debug('Error: ' + e.getMessage()+e.getlinenumber());
            return 'error: ' + e.getMessage();
        }
    }
    //change
    
    
    @AuraEnabled(cacheable=true)
    public static Map<string,object> getTodayPuchInData(){
        
        Id uId = UserInfo.getUserId();
        List<Map<string,object>> listMap = new List<Map<string,object>>();
        //Map<Id,RetailStore> outletMap = new Map<Id,RetailStore>();
        Map<string,object> returnMap = new Map<string,object>();
        
        List<Attendance_Logs__c> puncInData =[SELECT Id,Date__c,User__c,Start_time__c,Status__c,End_Time__c from Attendance_Logs__c where (User__c=:UserInfo.getUserId() AND Date__c=:System.today()) ORDER By createddate desc limit 1];
        
        List<visit> vL = new List<visit>([select Id,Status,Status__c,VisitorId,VisitPriority, PlannedVisitStartTime,PlaceId,Place.Name from Visit where VisitorId=:uId AND PlannedVisitStartTime != null AND PlannedVisitStartTime =TODAY order by createdDate DESC LIMIT 1000]);
        system.debug('vL'+ vL);
        List<task> tL = new List<task>([select Id,Status,OwnerId,Owner.Name from task where Status='Open'  AND OwnerId =:uId order by createdDate DESC LIMIT 1000]);
        //AND ReminderDateTime = TODAY  change by yogesh
        
        
        if(puncInData.size()>0) {
            returnMap.put('puncInData', puncInData);
            returnMap.put('taskList', tl.size());
            returnMap.put('visitList', vl);
            
            if(vL.size()>0){
                returnMap.put('outerTable', [select Id,Status,VisitorId,VisitPriority, PlannedVisitStartTime,PlaceId,Place.Name from Visit where VisitorId=:uId AND PlannedVisitStartTime != null AND PlannedVisitStartTime = TODAY order by createdDate DESC LIMIT 2]);
                returnMap.put('innerTable', vL);
                
            }else{
                returnMap.put('outerTable', vl);
                returnMap.put('innerTable', vL);
            }
            
        }else{
            returnMap.put('puncInData', tl.size());
            
            
            if(vL.size()>0){
                returnMap.put('outerTable', [select Id,Status,VisitorId,VisitPriority, PlannedVisitStartTime,PlaceId,Place.Name from Visit where VisitorId=:uId AND PlannedVisitStartTime != null AND PlannedVisitStartTime = TODAY order by createdDate DESC LIMIT 2]);
                returnMap.put('innerTable', vL);
            }else{
                returnMap.put('outerTable', vl);
                returnMap.put('innerTable', vL);
            }
        }
        return returnMap;
    }
    
    
    @AuraEnabled
    public static string updatePunchData(Map<String,Object> geoLocationMap,string odometerReading,string modeoftravel ){
        List<Attendance_Logs__c> puncInList=[SELECT Id,Date__c,User__c,Odometer_reading_In_KM__c,Start_time__c,End_Time__c,End_Day_Remarks__c from Attendance_Logs__c where (User__c=:UserInfo.getUserId() AND Date__c=:System.today()) AND (Start_time__c!=null ANd End_Time__c=:null ) ORDER By createddate desc];
        System.debug('Punch List'+puncInList);
        
        string latitude = String.valueOf(geoLocationMap.get('Latitude'));
        string longitude = String.valueOf(geoLocationMap.get('Longitude'));
        
        Map<String, String> addressMap = Eventgeolocationcontroller.getLocationAddressFromLatLong('AttendanceController',latitude, longitude);            
        if(puncInList.size()>0) {
            for(Attendance_Logs__c pun:puncInList) {
                pun.End_Time__c=System.now();
                pun.Out_latitude1__c = string.valueOf(geoLocationMap.get('Latitude'));
                pun.Out_longitude__c = string.valueOf (geoLocationMap.get('Longitude'));
                if(geoLocationMap.containsKey('endDayRemarks')){
                    pun.End_Day_Remarks__c = (String)geoLocationMap.get('endDayRemarks');
                }
                if (addressMap != Null) {
                    pun.Clock_out_Street__c = addressMap.get('street');
                    pun.Clock_out_State__c = addressMap.get('state');
                    pun.Clock_out_Locality__c = addressMap.get('locality');
                    pun.Clock_out_City__c = addressMap.get('city');
                    pun.Clock_out_Pincode__c =    addressMap.get('pincode');
                }
            } 
            update puncInList;
            
            Date selectDate = System.today();
            // Fetch task records with applied conditions
            List<Task> tasklistupdate = new List<Task>();
            List<Task> tasklist = [
                SELECT Id, Subject, Status,What.Name,Who.Name,Check_Out_Time_Task__c, Check_In_Time_Task__c, ActivityDate
                FROM Task 
                WHERE maps_Route__r.maps__Date__c = :selectDate 
                AND Check_Out_Time_Task__c = NULL 
                AND Check_In_Time_Task__c != NULL
                AND Status =:'Open'
                AND maps_Route__r.maps__User__c = :UserInfo.getUserId()
            ];
            for(Task ts:tasklist){
                ts.Status = 'Completed';
                ts.Auto_checked__c = true;
                
                tasklistupdate.add(ts);
                
            }
            if(tasklistupdate.size()>0){
                update tasklistupdate;
            }
            
            
            // Fetch task records with applied conditions
            List<Event> eventlistupdate = new List<Event>();
            List<Event> eventlist = [
                SELECT Id, Subject, Event_Status__c ,What.Name,Who.Name,Check_Out_Time_Event__c, Check_In_Time_Event__c, ActivityDate
                FROM Event 
                WHERE maps_Route__r.maps__Date__c = :selectDate 
                AND Check_Out_Time_Event__c = NULL 
                AND Check_In_Time_Event__c != NULL
                //AND Event_Status__c =:'Open'
                AND maps_Route__r.maps__User__c = :UserInfo.getUserId()
            ];
            for(event ts:eventlist){
                ts.Event_Status__c = 'Completed';
                ts.Auto_checked__c = true;
                ts.Check_Out_Time_Event__c = system.now();
                ts.Completion_Notes__c ='Auto checked out by the system';
                eventlistupdate.add(ts);
                
            }
            if(eventlistupdate.size()>0){
                update eventlistupdate;
            }
            
        }
        return 'Success';
        
    }
    
    @AuraEnabled(cacheable=true)
    public static Map<String,String> getUserData(){
        
        Map<String,String> userDataMap=new Map<String,String>();
        User use=[SELECT Id,FirstName,FullPhotoUrl,LastName,UserRole.Name,MiddleName from User where Id=:UserInfo.getUserId()];
        String fullName = '';
        if (use.FirstName != null) {
            fullName += use.FirstName + ' ';
        }
        if (use.MiddleName != null) {
            fullName += use.MiddleName + ' ';
        }
        if (use.LastName != null) {
            fullName += use.LastName;
        }
        
        // Trim any extra spaces and add to the map
        fullName = fullName.trim();
        userDataMap.put('FullName', fullName);
        userDataMap.put('FirstName',userinfo.getFirstName());
        userDataMap.put('Id',userinfo.getUserId());
        userDataMap.put('UserRoleName',use.UserRole.Name);   
        userDataMap.put('FullPhotoUrl',use.FullPhotoUrl);   
        
        System.debug('User data Map'+userDataMap);
        return userDataMap;
    }
    
    // Selfie Capture Screen ==================================
    @AuraEnabled
    public static string checkUserCurrentLocation(string lat,string longt,String visitId) {
        string message='';
        
        
        // else {
        message='success';
        //}
        
        System.debug('Message'+message);
        return message;
        
    }
    
    
    //@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@2
    @AuraEnabled
    public static void saveImageToSalesforce(String base64Data) {
        try {
            
            system.debug('base64Data'+base64Data);
            // Retrieve the latest relevant Attendance_Log__c record
            Attendance_Logs__c puncInList = [
                SELECT Id, Date__c, User__c,User__r.UserName, Odometer_reading_In_KM__c, Start_time__c, End_Time__c,Check_Out_Image_Url__c
                FROM Attendance_Logs__c
                WHERE User__c = :UserInfo.getUserId() 
                AND Date__c = :System.today()
                AND Start_time__c != null 
                AND End_Time__c = null
                ORDER BY CreatedDate DESC 
                LIMIT 1
            ];
            
            
            // Log the retrieved Attendance_Log__c record
            System.debug('puncInList: ' + puncInList);
            
            // Check if the record was found
            if (puncInList == null) {
                
                throw new AuraHandledException('No matching Attendance_Log__c record found for today with required conditions.');
            }
            
            // Convert the cleaned base64 data to a Blob
            Blob imageBlob = EncodingUtil.base64Decode(base64Data);
            
            // Log the Blob object
            System.debug('imageBlob: ' + imageBlob);
            
            // Create ContentVersion record (initial version of a new file)
            ContentVersion contentVersion = new ContentVersion();
            contentVersion.VersionData = imageBlob;
            contentVersion.Title ='Check Out';
            contentVersion.PathOnClient = 'CapturedImage.jpeg'; // Ensure correct file extension
            insert contentVersion;
            
            // Log the ContentVersion object after insertion
            System.debug('contentVersion after insert: ' + contentVersion);
            
            // Query for the ContentDocument Id of the newly created ContentVersion
            ContentVersion contentVersionResult = [
                SELECT ContentDocumentId
                FROM ContentVersion
                WHERE Id = :contentVersion.Id
                LIMIT 1
            ];
            
            // Log the result of the query
            System.debug('contentVersionResult: ' + contentVersionResult);
            
            // Create a ContentDocumentLink to associate it with Attendance_Log__c
            ContentDocumentLink contentDocumentLink = new ContentDocumentLink();
            contentDocumentLink.ContentDocumentId = contentVersionResult.ContentDocumentId;
            contentDocumentLink.LinkedEntityId = puncInList.Id; // Associate with Attendance_Log__c record
            contentDocumentLink.ShareType = 'V'; // Viewer permissions
            contentDocumentLink.Visibility = 'AllUsers'; // Ensure visibility
            
            // Log the ContentDocumentLink object before insert
            System.debug('contentDocumentLink before insert: ' + contentDocumentLink);
            
            insert contentDocumentLink;
            
            ContentDistribution cd = new ContentDistribution();
            cd.ContentVersionId  = contentVersion.Id;
            cd.Name = 'My Public Link';
            cd.PreferencesAllowViewInBrowser = true;
            cd.PreferencesLinkLatestVersion = true;
            insert cd;
            
            String publicUrl = [Select Id,DistributionPublicUrl from ContentDistribution Where Id =: cd.Id].DistributionPublicUrl;
            puncInList.Check_Out_Image_Url__c = publicUrl;
            update puncInList;
            
            
            // Log the final ContentDocumentLink record after insertion
            System.debug('contentDocumentLink after insert: ' + contentDocumentLink);
            
        } catch (Exception e) {
            // Log the exception error message
            System.debug('Error: ' + e.getMessage());
            throw new AuraHandledException('Error saving image: ' + e.getMessage());
        }
    }
    
    @AuraEnabled(Cacheable = true)
    Public static List<Event> getUserEvents(){
        Try{
            
        }Catch(Exception e){
            System.debug('stack '+ e.getStackTraceString());
            System.debug('error '+ e.getMessage());
        }
        Id uId = UserInfo.getUserId();
        Date CurrentDate = System.Today();
        
        Map<String,String> RouteIdMap = new Map<String,String>();
        Map<String,String> RouteMonthMap = new Map<String,String>();
        If(uId != null && CurrentDate != null){
            For(maps__Route__c m : [Select Id,maps__Date__c,Month__c from maps__Route__c where maps__Date__c =: CurrentDate AND maps__User__c =:uId]){
                RouteIdMap.put(m.Id,m.Id);
                RouteMonthMap.put(m.Month__c.substring(0,3),m.Id);                
            }
        }
        System.debug('month '+RouteMonthMap);
        Map<String,MTP__c> mtpMap;
        If(RouteMonthMap.size() > 0){
            mtpMap = New Map<String,MTP__c>([Select Id,User__c FROM MTP__c Where User__c =: uId AND MTP_Month__c IN: RouteMonthMap.KeySet()]);
        }
        List<Event> EventList = New List<Event>();
        If(RouteIdMap.size() > 0){
            EventList = [SELECT Id,Subject,Maps_Waypoint__r.Name,Event_Type__c,Event_Status__c FROM Event Where maps_Route__c IN: RouteIdMap.keySet() AND Event_Type__c = 'BY PJP'];
        }
        system.debug('EventList-->'+EventList);
        return EventList;        
    }
    
    @AuraEnabled(Cacheable = true)
    Public static List<Map<String,Integer>> getUserVisitCount(){
        Try{
            
            Id uId = UserInfo.getUserId();
            Date CurrentDate = System.Today();
            
            List<Attendance_Logs__c> puncInDatas =[SELECT Id,Date__c,User__c,Start_time__c,Status__c,End_Time__c from Attendance_Logs__c where (User__c=:UserInfo.getUserId() AND Date__c=:System.today()) ORDER By createddate desc limit 1];
            
            List<Map<String,Integer>> VisitList = New List<Map<String,Integer>>();
            Map<String,Integer> visitCountMap = new Map<String,Integer>();
            Integer progressCount = 0;
            Integer plannedCount = 0;
            Integer completedCount = 0;
            if(puncInDatas.size()>0){
                For(visit e : [SELECT Id,Status__c,VisitorId,Ownerid FROM visit where VisitorId=:uId AND Ownerid=:uId AND PlannedVisitStartTime =TODAY AND CreatedDate =TODAY ]){
                    plannedCount++;
                    if(e.Status__c != 'Completed'){
                        progressCount++;
                    }                 
                    else if(e.Status__c == 'Completed'){
                        completedCount++;
                    }
                }
                
                visitCountMap.put('inProgress',progressCount );
                visitCountMap.put('planned',plannedCount );
                visitCountMap.put('completed',completedCount );
                VisitList.add(visitCountMap);
            }
            return VisitList;
            
        }Catch(Exception e){
            System.debug('stack '+ e.getStackTraceString());
            System.debug('error '+ e.getMessage());
            return New List<Map<String,Integer>>();
        }
        
    }
    
    @AuraEnabled(Cacheable = true)
    Public static List<Attendance_Logs__c> checkUserLoginLog(){
        
        List<Attendance_Logs__c> logList = [Select id from Attendance_Logs__c WHERE User__c =: UserInfo.getUserId() AND Date__c =: System.Today() ];
        return logList;
    }
    
    // Method to calculate event count for the current user for today's date
    @AuraEnabled(cacheable=true)
    public static List<Task> getTaskForToday() {
        Date selectDate = System.today();
        
        try {
            // Fetch task records with applied conditions
            List<Task> tasklist = [
                SELECT Id, Subject, Status,What.Name,Who.Name,Check_Out_Time_Task__c, Check_In_Time_Task__c, ActivityDate
                FROM Task 
                WHERE maps_Route__r.maps__Date__c = :selectDate 
                AND Check_Out_Time_Task__c = NULL 
                AND Check_In_Time_Task__c != NULL
                AND Status =:'Open'
                AND maps_Route__r.maps__User__c = :UserInfo.getUserId()
            ];
            
            return tasklist;
        } catch (Exception e) {
            System.debug('Error fetching tasks: ' + e.getMessage());
            return new List<Task>(); // Return empty list if an error occurs
        }
    }
    
    //Add by anshul //
    
    @AuraEnabled(cacheable=true)
    public static Attendance_Logs__c getTodayRideData() {
        Id userId = UserInfo.getUserId();
        Date today = Date.today();
        
        List<Attendance_Logs__c> logs = [
            SELECT Id,Clock_in_City__c,Clock_out_City__c,Mode_of_Travel__c ,End_Ride_Time__c,Start_Ride_Time__c, Odometer_reading_In_KM_Checkin__c, Start_time__c, End_Time__c,Odometer_reading_In_KM__c
            FROM Attendance_Logs__c
            WHERE User__c = :userId AND Date__c = :today
            LIMIT 1
        ];
        system.debug('logs'+logs);
        return logs.isEmpty() ? null : logs[0];
    }
    
    
}