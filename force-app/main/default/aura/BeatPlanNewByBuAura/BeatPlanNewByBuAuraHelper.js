({
    resolveAndNavigate : function(component) {
        var action = component.get("c.getRtIdForCurrentUser");
        action.setCallback(this, function(response) {
            var state = response.getState();
            var rtId = (state === "SUCCESS") ? response.getReturnValue() : null;
            var url;
            if (rtId) {
                url = "/lightning/o/Beat_Plan__c/new?count=1&nooverride=1&recordTypeId=" + rtId + "&useRecordTypeCheck=0";
            } else {
                url = "/lightning/o/Beat_Plan__c/new?count=1&nooverride=1&useRecordTypeCheck=0";
            }
            window.location.assign(url);
        });
        $A.enqueueAction(action);
    }
})