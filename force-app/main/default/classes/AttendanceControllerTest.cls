@isTest
public class AttendanceControllerTest {
    
    @TestSetup
    static void setupTestData() {
        // Create TriggerSetting__c records
        /*List<TriggerSetting__c> triggerSettings = new List<TriggerSetting__c>{
new TriggerSetting__c(Name = 'taskTrigger', isActive__c = true),
new TriggerSetting__c(Name = 'eventTrigger', isActive__c = true),
new TriggerSetting__c(Name = 'mapsRouteTrigger', isActive__c = true),
new TriggerSetting__c(Name = 'mapsWaypointTrigger', isActive__c = true),
new TriggerSetting__c(Name = 'AttendancelogTrigger', isActive__c = true),
new TriggerSetting__c(Name = 'ContentVersionTrigger', isActive__c = true)
};
insert triggerSettings;*/
        
        LocationIntegration__c locationSetting = new LocationIntegration__c();
        locationSetting.Name = 'MappleIndia';
        locationSetting.Key__c = '626a85c83604d2e16f3d0614de93b2ff';
        locationSetting.Endpoint__c = 'https://apis.mappls.com/advancedmaps/v1/';
        insert locationSetting;
        
        // Create MTP__c record
        MTP__c mtpRecord = new MTP__c(
            MTP_Month__c = 'Nov',
            Year__c = '2024',
            User__c = UserInfo.getUserId()
        );
        insert mtpRecord;
        
        // Create Event records
        List<Event> eventList = new List<Event>{
            new Event(
                OwnerId = UserInfo.getUserId(),
                Subject = 'Team Meeting 1',
                StartDateTime = System.now(),
                EndDateTime = System.now().addMinutes(50),
                Location = 'Conference Room A',
                Description = 'Discuss project updates.',
                IsAllDayEvent = false
            ),
                new Event(
                    OwnerId = UserInfo.getUserId(),
                    Subject = 'Team Meeting 2',
                    StartDateTime = System.now().addHours(1),
                    EndDateTime = System.now().addHours(2),
                    Location = 'Conference Room B',
                    Description = 'Plan for the next sprint.',
                    IsAllDayEvent = false
                )
                };
                    insert eventList;
        
        maps__Route__c route = new maps__Route__c();
        route.Name = 'Route -28/02/2025-Kaithal';
        route.maps__Date__c = System.today();
        route.maps__User__c = UserInfo.getUserId();
        insert route;
        
        
        
        Attendance_Logs__c Ad =  new Attendance_Logs__c();
        Ad.User__c = UserInfo.getUserId();
        Ad.Start_time__c = DateTime.now().addHours(-8);
        // Ad.End_Time__c = DateTime.now().addHours(-6);
        
        
        insert Ad;
        
        Task t = new Task();
        t.Priority = 'Normal';
        t.Status = 'Open';
        t.OwnerId = UserInfo.getUserId();
        
        t.Subject = 'Check In @ Aarcity Infrastructure Pvt Ltd';
        t.maps_Route__c = route.Id;
        t.Attendance_Logs__c = Ad.id;
        // insert t;
    }
    
    private static List<Attendance_Logs__c> createAttendanceLogs() {
        // Helper method to create Attendance Log records
        List<Attendance_Logs__c> logs = new List<Attendance_Logs__c>{
            new Attendance_Logs__c(
                User__c = UserInfo.getUserId(),
                Start_time__c = DateTime.now().addHours(-6),
                End_Time__c = DateTime.now().addHours(-5)
            )
                };
                    insert logs;
        return logs;
    }
    
    /* @isTest
private static void testAttendanceApiService() {
// Test the Attendance API Service with mock data
Test.setMock(HttpCalloutMock.class, new AttendanceApiMock());
List<Attendance_Logs__c> attendanceLogs = createAttendanceLogs();

Test.startTest();
AttendanceApiService service = new AttendanceApiService();
System.enqueueJob(service);
Test.stopTest();

// Validate Attendance Log processing
for (Attendance_Logs__c attendance : attendanceLogs) {
if (attendance.Start_time__c != null && attendance.End_Time__c == null) {
System.assertEquals('EMP123', attendance.User__r.EMP_id__c, 'The EMP_id__c should match for the User.');
} else if (attendance.Start_time__c != null && attendance.End_Time__c != null) {
System.assertNotEquals(null, attendance.End_Time__c, 'End time should be set if attendance is complete.');
}
}
} */
    
    @isTest
    private static void testSaveImageToSalesforce() {
        // Test saving an image to Salesforce
        //Test.setMock(HttpCalloutMock.class, new AttendanceApiMock());
        Attendance_Logs__c attendanceLog = new Attendance_Logs__c(
            User__c = UserInfo.getUserId(),
            Date__c = System.today(),
            Start_time__c = System.now()
        );
        insert attendanceLog;
        
        String base64Image = EncodingUtil.base64Encode(Blob.valueOf('Sample image data'));
        
        Test.startTest();
        AttendanceController.saveImageToSalesforce(base64Image);
        Test.stopTest();
        
        // Validate the ContentVersion creation
        ContentVersion version = [
            SELECT Id, Title, ContentDocumentId FROM ContentVersion LIMIT 1
        ];
        System.assertNotEquals(null, version, 'ContentVersion should be created.');
        
        // Validate ContentDocumentLink association
        ContentDocumentLink link = [
            SELECT Id, ContentDocumentId FROM ContentDocumentLink WHERE LinkedEntityId = :attendanceLog.Id LIMIT 1
        ];
        System.assertEquals(version.ContentDocumentId, link.ContentDocumentId, 'ContentDocumentLink should be correct.');
    }
    
    @isTest
    private static void testGetTodayPunchInData() {
        // Test fetching today's punch-in data
        Map<String, Object> punchData = AttendanceController.getTodayPuchInData();
        
        System.assertNotEquals(null, punchData, 'Punch data should not be null');
        System.assert(punchData.containsKey('puncInData'), 'Punch data should contain "puncInData" key');
        System.assert(punchData.containsKey('outerTable'), 'Punch data should contain "outerTable" key');
        System.assert(punchData.containsKey('innerTable'), 'Punch data should contain "innerTable" key');
    }
    
    /*@isTest
private static void testInsertCurrentLocation() {
// Test inserting the current location
String base64Image = EncodingUtil.base64Encode(Blob.valueOf('Sample image data'));
Map<String, Object> geoLocationMap = new Map<String, Object>{
'Latitude' => '37.7749',
'Longitude' => '-122.4194'
};
Map<String, String> getUser = AttendanceController.getUserData();
System.assertNotEquals(null, getUser, 'User data should not be null.');
System.assert(getUser.containsKey('FirstName'), 'User data should contain the "FirstName" key.');
System.assert(getUser.containsKey('Id'), 'User data should contain the "Id" key.');
System.assert(getUser.containsKey('UserRoleName'), 'User data should contain the "UserRoleName" key.');

RecordType rt = [SELECT Id FROM RecordType LIMIT 1];
AttendanceController.checkUserCurrentLocation('37.7749', '-122.4194',null);
String result = AttendanceController.insertCurrentLocation(geoLocationMap, 'Present', '100', 'base64Image');
String resultss= AttendanceController.updatePunchData(geoLocationMap, '10', 'Car');
AttendanceController.checkUserLoginLog();
AttendanceController.getTaskForToday();
AttendanceController.getUserEventCount();
System.assertEquals('success', result, 'Insert current location should return success');
String results = AttendanceController.getRecordTypeName(rt.Id);
System.assertNotEquals(null, results, 'RecordType name should not be null');
List<Event> evenlist = AttendanceController.getUserEvents();
System.assertEquals('Success', resultss, 'Update punch data should return Success');
}*/
    
    // Mock class using your actual response format
    public class MockHttpResponseGenerator implements HttpCalloutMock {
        public HTTPResponse respond(HTTPRequest req) {
            HttpResponse res = new HttpResponse();
            res.setHeader('Content-Type', 'application/json');
            res.setStatusCode(200);
            
            String mockBody = '{' +
                '"responseCode": 200,' +
                '"version": "281.239",' +
                '"results": [' +
                '{' +
                '"houseNumber": "7",' +
                '"houseName": "",' +
                '"poi": "Royal Koas",' +
                '"poi_dist": "4",' +
                '"street": "Satguru Ram Singh Marg",' +
                '"street_dist": "35",' +
                '"subSubLocality": "",' +
                '"subLocality": "Kirti Nagar Industrial Area",' +
                '"locality": "Kirti Nagar",' +
                '"village": "",' +
                '"district": "West District",' +
                '"subDistrict": "Patel Nagar",' +
                '"city": "New Delhi",' +
                '"state": "Delhi",' +
                '"pincode": "110015",' +
                '"lat": "28.6408672",' +
                '"lng": "77.1358442",' +
                '"area": "India",' +
                '"isRooftop": false,' +
                '"formatted_address": "7, Satguru Ram Singh Marg, Kirti Nagar Industrial Area, Kirti Nagar, New Delhi, Delhi. 4 m from Royal Koas, Pin-110015 (India)"' +
                '}' +
                ']' +
                '}';
            
            res.setBody(mockBody);
            return res;
        }
    }
    @isTest
    static void testInsertOrUpdateRide_InsertCase() {
        // Set up test data
        String odometer = '120';
        String modeoftravel = 'Car';
        String startRideTime = String.valueOf(System.now());
        String base64Image = EncodingUtil.base64Encode(Blob.valueOf('Test image data'));
        
        // Ensure no existing Attendance_Log__c for today
        List<Attendance_Logs__c> logsToDelete = [
            SELECT Id FROM Attendance_Logs__c 
            WHERE OwnerId = :UserInfo.getUserId() AND Date__c = :Date.today()
        ];
        delete logsToDelete;
        
        Test.startTest();
        AttendanceController.insertOrUpdateRide(odometer, modeoftravel, base64Image, startRideTime);
        Test.stopTest();
        
        // Assert record was inserted
        List<Attendance_Logs__c> insertedLogs = [
            SELECT Id, Odometer_reading_In_KM_Checkin__c, Mode_of_Travel__c, Check_In_Image_Url__c 
            FROM Attendance_Logs__c 
            WHERE OwnerId = :UserInfo.getUserId() AND Date__c = :Date.today()
        ];
        System.assertEquals(1, insertedLogs.size());
        System.assertEquals(odometer, insertedLogs[0].Odometer_reading_In_KM_Checkin__c);
        System.assertEquals(modeoftravel, insertedLogs[0].Mode_of_Travel__c);
        System.assertNotEquals(null, insertedLogs[0].Check_In_Image_Url__c);
    }
    
    
    @isTest
    static void testEndOrUpdateRide_NoEvent_UpdateLogWithImage() {
        // Step 1: Setup - Create Attendance_Log__c for today
        Attendance_Logs__c log = new Attendance_Logs__c(
            OwnerId = UserInfo.getUserId(),
            User__c = UserInfo.getUserId(),
            Odometer_reading_In_KM_Checkin__c = '100',
            Status__c = 'Present',
            Date__c = Date.today()
        );
        insert log;
        
        // Step 2: Prepare test image
        String odometer = '250';
        String base64Image = EncodingUtil.base64Encode(Blob.valueOf('Sample checkout image'));
        
        Test.startTest();
        String result = AttendanceController.endOrUpdateRide(odometer, base64Image);
        Test.stopTest();
        
        // Step 3: Assert result is null (since no event found)
        System.assertEquals(null, result);
        
        // Step 4: Validate updated attendance log
        Attendance_Logs__c updatedLog = [
            SELECT Id, Odometer_reading_In_Km__c, End_Ride_Time__c, Check_Out_Image_Url__c
            FROM Attendance_Logs__c
            WHERE Id = :log.Id
        ];
        System.assertEquals(odometer, updatedLog.Odometer_reading_In_Km__c);
        System.assertNotEquals(null, updatedLog.End_Ride_Time__c);
        System.assertNotEquals(null, updatedLog.Check_Out_Image_Url__c);
    }
    
    
    
    
    @isTest
    static void testGetLocationAddressFromLatLong() {
        // Register the mock callout
        Test.setMock(HttpCalloutMock.class, new MockHttpResponseGenerator());
        String base64Image = EncodingUtil.base64Encode(Blob.valueOf('Sample image data'));
        Map<String, Object> geoLocationMap = new Map<String, Object>{
            'Latitude' => '37.7749',
                'Longitude' => '-122.4194'
                };
                    
                    Test.startTest();
        String result = AttendanceController.insertCurrentLocation(geoLocationMap, 'Present', '100', 'base64Image');
        
        Test.stopTest();
        
    }
    @isTest
    private static void testInsertCurrentLocation() {
        // Register the mock callout before making the web service call
        Test.setMock(HttpCalloutMock.class, new MockHttpResponseGenerator());
        
        String base64Image = EncodingUtil.base64Encode(Blob.valueOf('Sample image data'));
        Map<String, Object> geoLocationMap = new Map<String, Object>{
            'Latitude' => '37.7749',
                'Longitude' => '-122.4194'
                };
                    
                    // Get user data (no callout needed)
                    Map<String, String> getUser = AttendanceController.getUserData();
        System.assertNotEquals(null, getUser, 'User data should not be null.');
        System.assert(getUser.containsKey('FirstName'), 'User data should contain the "FirstName" key.');
        System.assert(getUser.containsKey('Id'), 'User data should contain the "Id" key.');
        System.assert(getUser.containsKey('UserRoleName'), 'User data should contain the "UserRoleName" key.');
        
        // Get a record type (no callout needed)
        RecordType rt = [SELECT Id FROM RecordType LIMIT 1];
        
        // Check location (this might need a mock if it makes callouts)
        AttendanceController.checkUserCurrentLocation('37.7749', '-122.4194', null);
        
        // Test insert with mock callout
        Test.startTest();
        String result = AttendanceController.insertCurrentLocation(geoLocationMap, 'Present', '100', 'base64Image');
        Test.stopTest();
        
        // Test other methods
        String resultss = AttendanceController.updatePunchData(geoLocationMap, '10', 'Car');
        AttendanceController.checkUserLoginLog();
        AttendanceController.getTaskForToday();
        AttendanceController.getUserVisitCount();
        
        System.assertEquals('success', result, 'Insert current location should return success');
        String results = AttendanceController.getRecordTypeName(rt.Id);
        System.assertNotEquals(null, results, 'RecordType name should not be null');
        List<Event> evenlist = AttendanceController.getUserEvents();
        System.assertEquals('Success', resultss, 'Update punch data should return Success');
    }
    
    
    
}