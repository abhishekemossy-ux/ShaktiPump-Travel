// Test: saveTravelExpense with existing expenseId should UPDATE not INSERT
String existingId = 'a5hez000001f4BxAAI'; // Draft record

Map<String, String> result = TravelExpenseController.saveTravelExpense(
    existingId,
    '2026-04-01T10:00',
    '2026-04-05T18:00',
    'a5lez00000003E1AAI',
    'Indore - UPDATED',
    '',
    false,
    'Draft',
    new List<Travel_Expense_Line__c>()
);

System.debug('headerId returned: ' + result.get('headerId'));
System.debug('Same as existing? ' + (result.get('headerId') == existingId));

// Verify no new record created
List<Travel_Expense__c> drafts = [SELECT Id, Location__c FROM Travel_Expense__c WHERE Status__c = 'Draft'];
System.debug('Total Draft records: ' + drafts.size());
for(Travel_Expense__c d : drafts) {
    System.debug('Draft: ' + d.Id + ' | Location: ' + d.Location__c);
}
