/**
 * Computes the FULL approval hierarchy display for an Event__c — every level (8 total)
 * with current status (approved / rejected / pending / not_started / skipped). Used by
 * the eventApprovalProgress LWC that surfaces the approval ladder on the record page.
 *
 * The 8 levels mirror the Domestic_Evet_5_Levels approval process:
 *   L1..L5 → related-user-field on the Event (L1_Manager__c, L2_Manager__c, L3_Manager__c,
 *            L4_Approval__c, L5_Approver__c)
 *   L6..L8 → specific hardcoded users (Dr. Deepak, Sanat, Dr. Ashok)
 *
 * Matching logic:
 *   - We resolve every level's approver UserId upfront (field-based + username lookups).
 *   - Then we walk ProcessInstanceStep + ProcessInstanceWorkitem rows and match each
 *     actor against the per-level UserId so a SKIPPED L1 (blank field) doesn't get
 *     mis-labeled as the L2 approver's slot.
 */
public with sharing class EventApprovalProgressController {

    public class Step {
        @AuraEnabled public String label;
        @AuraEnabled public String approverName;
        @AuraEnabled public String status;        // approved | rejected | pending | not_started | submitted | skipped
        @AuraEnabled public Datetime actedAt;
        @AuraEnabled public String comments;
        @AuraEnabled public String iconName;
        @AuraEnabled public String variantClass;
    }

    public class Progress {
        @AuraEnabled public List<Step> steps;
        @AuraEnabled public String processStatus;
        @AuraEnabled public String message;
    }

    // Field-based levels (L1..L5).
    private static final List<String> FIELD_LEVELS = new List<String>{
        'L1_Manager__c', 'L2_Manager__c', 'L3_Manager__c', 'L4_Approval__c', 'L5_Approver__c'
    };
    // Hardcoded user-based levels (L6..L8) — username PREFIXES (sandbox-suffix tolerant).
    // The Domestic_Evet_5_Levels AP defines these as user-type approvers; we resolve them
    // via `Username LIKE '<prefix>%'` so the same code works in dev / UAT / prod regardless
    // of the .devorg / .uat / no-suffix variations and the .poc.invalid quirk for Deepak TS.
    private static final List<String> USER_LEVEL_PREFIXES = new List<String>{
        'deepak.ts.uat@hmt.com',
        'sanat.uat@healthium.quadrafort.com',
        'ashok@healthium.quadrafort.com'
    };

    @AuraEnabled(cacheable=true)
    public static Progress getProgress(Id eventId) {
        Progress p = new Progress();
        p.steps = new List<Step>();
        if (eventId == null) {
            p.message = 'No event context.';
            return p;
        }

        Event__c evt;
        for (Event__c row : [
            SELECT Id, OwnerId, Owner.Name,
                   Type__c, Total_Budget_Cost__c, Applicable_Vertical__c, Is_OEM__c,
                   L1_Manager__c, L1_Manager__r.Name,
                   L2_Manager__c, L2_Manager__r.Name,
                   L3_Manager__c, L3_Manager__r.Name,
                   L4_Approval__c, L4_Approval__r.Name,
                   L5_Approver__c, L5_Approver__r.Name
            FROM Event__c WHERE Id = :eventId LIMIT 1
        ]) evt = row;
        if (evt == null) { p.message = 'Event not found.'; return p; }

        // Submitter's manager — only used for 1-level AP. Separate query because
        // Event.Owner is polymorphic (Name) so we can't traverse Owner.Manager directly.
        Id ownerManagerId; String ownerManagerName;
        for (User u : [SELECT ManagerId, Manager.Name FROM User WHERE Id = :evt.OwnerId LIMIT 1]) {
            ownerManagerId = u.ManagerId;
            ownerManagerName = u.Manager != null ? u.Manager.Name : null;
        }

        ProcessInstance pi;
        for (ProcessInstance row : [
            SELECT Id, Status, ProcessDefinitionId, ProcessDefinition.DeveloperName FROM ProcessInstance
            WHERE TargetObjectId = :eventId
            ORDER BY CreatedDate DESC LIMIT 1
        ]) pi = row;

        // AP-aware ladder. BRD §10.5: HAP/NTP + Budget ≤ ₹7,500 + Vertical=Advanced Surgery
        // routes through the 1-level Domestic_Event_Approval_L_1 AP (approver = submitter's Manager).
        // Everything else stays on the 8-level ladder.
        String apName = pi != null ? pi.ProcessDefinition.DeveloperName : predictApFromEvent(evt);

        // Non–Advanced-Surgery business units (IB and Sironix) render a FIXED canonical hierarchy for
        // BOTH Draft and Submitted: the rows, order and names never change on submission — only the
        // status decoration (highlight current / tick approved) does. Driving the display from the
        // canonical list (instead of the live ProcessNode dump) keeps the Approval Progress clean and
        // unique per the configured workflow and removes every per-AP-version quirk that produced
        // wrong approvers, extra/duplicate levels, creators-as-approvers, or alphabetically-reordered
        // steps. Advanced Surgery is untouched and keeps the field-based ladder below.
        if (evt.Applicable_Vertical__c == 'IB (AS)') {
            buildIbProgress(p, evt, pi);          // L1/L2 from the originator's manager hierarchy
            return p;
        }
        if (evt.Applicable_Vertical__c == 'Sironix' || evt.Applicable_Vertical__c == 'IB (Sironix)') {
            buildSironixProgress(p, evt, pi);     // fixed approver chain per the configured workflow
            return p;
        }

        List<LevelInfo> ladder = isOneLevelAp(apName)
            ? buildOneLevelLadder(ownerManagerId, ownerManagerName)
            : buildLadder(evt);

        if (pi == null) {
            p.processStatus = 'Not Submitted';
            p.message = 'Event has not been submitted for approval yet. Hierarchy below shows who will approve when submitted.';
            addSubmittedStep(p, evt, false, null);
            for (LevelInfo lv : ladder) emitPlaceholder(p, lv, 'not_started');
            return p;
        }
        p.processStatus = pi.Status;

        List<ProcessInstanceStep> hist = [
            SELECT Id, StepStatus, ActorId, OriginalActorId, Comments, CreatedDate
            FROM ProcessInstanceStep WHERE ProcessInstanceId = :pi.Id
            ORDER BY CreatedDate ASC
        ];
        List<ProcessInstanceWorkitem> pending = [
            SELECT Id, ActorId, OriginalActorId FROM ProcessInstanceWorkitem
            WHERE ProcessInstanceId = :pi.Id
        ];

        Datetime submittedAt;
        String submittedComments;
        Id submitterId;
        Boolean processTerminated = false;

        // Sequential walk: PIS rows come in chronological order (which mirrors AP step order).
        // We advance a ladder pointer past null-userId slots (auto-skipped by SF when the
        // related-user-field is blank) and assign each PIS row to the current ladder slot.
        // This correctly handles repeated approvers (Sanat at L2+L7, Ashok at L3+L8) where
        // the previous greedy actor-match would dump both Sanat rows into L2.
        Map<Integer, ProcessInstanceStep> stepByLevel = new Map<Integer, ProcessInstanceStep>();
        Integer ladderIdx = 0;
        for (ProcessInstanceStep s : hist) {
            if (s.StepStatus == 'Started') {
                submittedAt = s.CreatedDate;
                submittedComments = s.Comments;
                submitterId = s.ActorId != null ? s.ActorId : s.OriginalActorId;
                continue;
            }
            // Advance past auto-skipped ladder slots (no approver field set).
            while (ladderIdx < ladder.size() && ladder[ladderIdx].userId == null) {
                ladderIdx++;
            }
            if (ladderIdx >= ladder.size()) break; // ran out of ladder; shouldn't happen
            stepByLevel.put(ladder[ladderIdx].levelNum, s);
            ladderIdx++;
            if (s.StepStatus == 'Rejected' || s.StepStatus == 'Removed') processTerminated = true;
        }

        // Pending workitem(s): the current AP step. Place at the next un-assigned, non-skipped
        // ladder slot starting from where the PIS history left off.
        Map<Integer, ProcessInstanceWorkitem> pendingByLevel = new Map<Integer, ProcessInstanceWorkitem>();
        Integer pendingIdx = ladderIdx;
        for (ProcessInstanceWorkitem w : pending) {
            while (pendingIdx < ladder.size() && ladder[pendingIdx].userId == null) {
                pendingIdx++;
            }
            if (pendingIdx >= ladder.size()) break;
            pendingByLevel.put(ladder[pendingIdx].levelNum, w);
            pendingIdx++;
        }

        // Emit submitted header step
        Step sub = new Step();
        sub.label = 'Submitted';
        sub.status = 'submitted';
        sub.iconName = 'utility:upload';
        sub.variantClass = 'slds-text-color_default';
        sub.actedAt = submittedAt;
        sub.comments = submittedComments;
        sub.approverName = (submitterId != null)
            ? resolveUserName(new Set<Id>{submitterId}).get(submitterId)
            : (evt.Owner != null ? evt.Owner.Name : 'Owner');
        p.steps.add(sub);

        // Emit each of the 8 levels by ladder order
        for (LevelInfo lv : ladder) {
            if (stepByLevel.containsKey(lv.levelNum)) {
                ProcessInstanceStep s = stepByLevel.get(lv.levelNum);
                Step st = new Step();
                st.label = 'L' + lv.levelNum;
                if (s.StepStatus == 'Approved') {
                    st.status = 'approved'; st.iconName = 'utility:success'; st.variantClass = 'slds-text-color_success';
                } else if (s.StepStatus == 'Rejected' || s.StepStatus == 'Removed') {
                    st.status = 'rejected'; st.iconName = 'utility:close'; st.variantClass = 'slds-text-color_error';
                } else {
                    st.status = 'pending'; st.iconName = 'utility:clock'; st.variantClass = 'slds-text-color_default';
                }
                st.actedAt = s.CreatedDate;
                st.comments = s.Comments;
                // ActorId = actual approver (after any reassignment). Prefer it over the
                // ladder's pre-resolved userName (Event field), which holds the originally-
                // assigned approver and stays stale after a Reassign.
                Id actorId = s.ActorId != null ? s.ActorId : s.OriginalActorId;
                st.approverName = (actorId != null)
                    ? resolveUserName(new Set<Id>{actorId}).get(actorId)
                    : (lv.userName != null ? lv.userName : 'System');
                p.steps.add(st);
            } else if (pendingByLevel.containsKey(lv.levelNum)) {
                ProcessInstanceWorkitem w = pendingByLevel.get(lv.levelNum);
                Step st = new Step();
                st.label = 'L' + lv.levelNum + ' (Pending)';
                st.status = 'pending'; st.iconName = 'utility:clock'; st.variantClass = 'slds-text-color_default';
                // Pending workitem's ActorId reflects current assignment (post-reassign).
                Id pendActor = w.ActorId != null ? w.ActorId : w.OriginalActorId;
                st.approverName = (pendActor != null)
                    ? resolveUserName(new Set<Id>{pendActor}).get(pendActor)
                    : (lv.userName != null ? lv.userName : 'TBD');
                p.steps.add(st);
            } else if (lv.userId == null) {
                Step st = new Step();
                st.label = 'L' + lv.levelNum + ' (Skipped)';
                st.status = 'skipped'; st.iconName = 'utility:routing_offline'; st.variantClass = 'slds-text-color_weak';
                st.approverName = 'No approver — auto-skipped';
                p.steps.add(st);
            } else {
                Step st = new Step();
                st.label = 'L' + lv.levelNum + (processTerminated ? ' (Not reached)' : ' (Not started)');
                st.status = 'not_started'; st.iconName = 'utility:routing_offline'; st.variantClass = 'slds-text-color_weak';
                st.approverName = lv.userName;
                p.steps.add(st);
            }
        }
        return p;
    }

    private class LevelInfo {
        Integer levelNum;
        Id userId;
        String userName;
    }

    private static List<LevelInfo> buildLadder(Event__c evt) {
        // Field-based L1..L5
        List<LevelInfo> ladder = new List<LevelInfo>();
        Integer lvlCounter = 0;
        for (String f : FIELD_LEVELS) {
            lvlCounter++;
            LevelInfo li = new LevelInfo();
            li.levelNum = lvlCounter;
            if (f == 'L1_Manager__c' && evt.L1_Manager__c != null) {
                li.userId = evt.L1_Manager__c; li.userName = evt.L1_Manager__r != null ? evt.L1_Manager__r.Name : null;
            } else if (f == 'L2_Manager__c' && evt.L2_Manager__c != null) {
                li.userId = evt.L2_Manager__c; li.userName = evt.L2_Manager__r != null ? evt.L2_Manager__r.Name : null;
            } else if (f == 'L3_Manager__c' && evt.L3_Manager__c != null) {
                li.userId = evt.L3_Manager__c; li.userName = evt.L3_Manager__r != null ? evt.L3_Manager__r.Name : null;
            } else if (f == 'L4_Approval__c' && evt.L4_Approval__c != null) {
                li.userId = evt.L4_Approval__c; li.userName = evt.L4_Approval__r != null ? evt.L4_Approval__r.Name : null;
            } else if (f == 'L5_Approver__c' && evt.L5_Approver__c != null) {
                li.userId = evt.L5_Approver__c; li.userName = evt.L5_Approver__r != null ? evt.L5_Approver__r.Name : null;
            }
            ladder.add(li);
        }
        // User-based L6..L8 — resolve each prefix to an active User via LIKE.
        // Done per-prefix (not IN-list) so each level picks its OWN best match in ladder order.
        for (String prefix : USER_LEVEL_PREFIXES) {
            lvlCounter++;
            LevelInfo li = new LevelInfo();
            li.levelNum = lvlCounter;
            String pattern = prefix + '%';
            List<User> matches = [
                SELECT Id, Name, Username FROM User
                WHERE Username LIKE :pattern AND IsActive = true
                ORDER BY Username ASC LIMIT 1
            ];
            if (!matches.isEmpty()) {
                li.userId = matches[0].Id;
                li.userName = matches[0].Name;
            }
            ladder.add(li);
        }
        return ladder;
    }

    private static Boolean isOneLevelAp(String apName) {
        return apName == 'Domestic_Event_Approval_L_1';
    }

    // For pre-submit prediction (no PI yet) — mirror entry criteria of Domestic_Event_Approval_L_1
    // so the ladder shows 1 level if the event WOULD route through the 1-level AP.
    private static String predictApFromEvent(Event__c evt) {
        if (evt.Applicable_Vertical__c == 'Advanced Surgery'
            && evt.Type__c != null
            && (evt.Type__c == 'Healthium Awareness Program' || evt.Type__c == 'Nurses Training Program')
            && evt.Total_Budget_Cost__c != null
            && evt.Total_Budget_Cost__c > 0
            && evt.Total_Budget_Cost__c <= 7500) {
            return 'Domestic_Event_Approval_L_1';
        }
        return 'Domestic_Evet_5_Levels';
    }

    private static List<LevelInfo> buildOneLevelLadder(Id managerId, String managerName) {
        LevelInfo lv = new LevelInfo();
        lv.levelNum = 1;
        lv.userId = managerId;
        lv.userName = managerName;
        return new List<LevelInfo>{ lv };
    }

    private static Map<Id, String> resolveUserName(Set<Id> ids) {
        Map<Id, String> m = new Map<Id, String>();
        for (User u : [SELECT Id, Name FROM User WHERE Id IN :ids]) m.put(u.Id, u.Name);
        return m;
    }

    private static String designationName(String designation, String name) {
        return String.isNotBlank(name) ? (designation + ' - ' + name) : designation;
    }

    /**
     * Shared canonical-hierarchy renderer for the non–Advanced-Surgery business units (IB and
     * Sironix). The caller supplies a FIXED ordered list of level labels + approver names; this
     * method renders exactly those rows for BOTH Draft and Submitted so the displayed hierarchy is
     * always clean, unique and identical across states (QA: no duplicate/redundant approvers; Draft
     * == Submitted). Because the display is driven by this fixed list — not by the live ProcessNode
     * dump — the per-AP-version quirks (extra nodes, creators leaking into labels, wrong-version
     * routing, alphabetical reordering) can never produce duplicates. On submission we only DECORATE
     * status from the live ProcessInstance: the approval is linear, so the count of completed steps
     * maps 1:1 to the level reached (auto-skipped nodes never produce a step), the current step is
     * highlighted as pending and approved steps are ticked.
     */
    private static void buildCanonicalProgress(Progress p, ProcessInstance pi, String headerLabel,
                                               String ownerName, List<String> labels, List<String> approvers) {
        Boolean submitted = (pi != null);
        Integer approvedCount = 0;
        Boolean rejected = false;
        Datetime submittedAt;
        if (submitted) {
            p.processStatus = pi.Status;
            for (ProcessInstanceStep s : [
                SELECT StepStatus, CreatedDate FROM ProcessInstanceStep
                WHERE ProcessInstanceId = :pi.Id ORDER BY CreatedDate ASC
            ]) {
                if (s.StepStatus == 'Started') { submittedAt = s.CreatedDate; continue; }
                if (s.StepStatus == 'Approved') { approvedCount++; }
                else if (s.StepStatus == 'Rejected' || s.StepStatus == 'Removed') { rejected = true; break; }
            }
        } else {
            p.processStatus = 'Not Submitted';
            p.message = 'Event is in Draft. The approval hierarchy below applies when it is submitted. '
                      + 'After submission the current approver is highlighted and approved steps are ticked.';
        }

        Step hdr = new Step();
        hdr.label = headerLabel;
        hdr.status = 'submitted';
        hdr.iconName = 'utility:upload';
        hdr.variantClass = 'slds-text-color_default';
        hdr.approverName = ownerName;
        hdr.actedAt = submittedAt;
        p.steps.add(hdr);

        Integer currentLevel = approvedCount + 1; // 1-based index of the step awaiting action
        Boolean overallApproved = (pi != null && pi.Status == 'Approved');
        for (Integer i = 0; i < labels.size(); i++) {
            Integer lvl = i + 1;
            Step st = new Step();
            st.label = labels[i];
            st.approverName = approvers[i];
            if (!submitted) {
                st.status = 'not_started'; st.iconName = 'utility:routing_offline'; st.variantClass = 'slds-text-color_weak';
            } else if (lvl <= approvedCount || overallApproved) {
                st.status = 'approved'; st.iconName = 'utility:success'; st.variantClass = 'slds-text-color_success';
            } else if (rejected && lvl == currentLevel) {
                st.status = 'rejected'; st.label = labels[i] + ' (Rejected)';
                st.iconName = 'utility:close'; st.variantClass = 'slds-text-color_error';
            } else if (!rejected && lvl == currentLevel) {
                st.status = 'pending'; st.label = labels[i] + ' (Pending)';
                st.iconName = 'utility:clock'; st.variantClass = 'slds-text-color_default';
            } else {
                st.status = 'not_started';
                st.label = rejected ? (labels[i] + ' (Not reached)') : labels[i];
                st.iconName = 'utility:routing_offline'; st.variantClass = 'slds-text-color_weak';
            }
            p.steps.add(st);
        }
    }

    /**
     * IB Emerging-Market / OEM (Division = 'IB (AS)'). L1/L2 names come from the originator's manager
     * hierarchy; L3..L5 are fixed reviewers; L4 is Anuj (OEM) or Kedar (Emerging) per Is_OEM__c.
     */
    private static void buildIbProgress(Progress p, Event__c evt, ProcessInstance pi) {
        Boolean isOem = (evt.Is_OEM__c == true);
        // L1 = owner's manager, L2 = manager's manager (Owner is polymorphic, so query User directly).
        String l1Name, l2Name;
        for (User u : [SELECT Manager.Name, Manager.ManagerId, Manager.Manager.Name
                       FROM User WHERE Id = :evt.OwnerId LIMIT 1]) {
            l1Name = (u.Manager != null) ? u.Manager.Name : null;
            l2Name = (u.Manager != null && u.Manager.Manager != null) ? u.Manager.Manager.Name : null;
        }
        List<String> labels = new List<String>{ 'L1', 'L2', 'L3', 'L4', 'L5' };
        List<String> approvers = new List<String>{
            designationName('Regional Team', l1Name),
            designationName('Regional Leads', l2Name),
            'Dr. Deepak',
            (isOem ? 'Anuj' : 'Kedar'),
            'Dr. Ashok'
        };
        buildCanonicalProgress(p, pi, 'Initiator (MSO)',
            (evt.Owner != null ? evt.Owner.Name : 'Owner'), labels, approvers);
    }

    /**
     * Sironix Domestic (Division = 'Sironix') and Sironix IB (Division = 'IB (Sironix)'). Fixed
     * approver chains per the configured workflow. The event creators (Aakarsh / Sagar) appear only
     * as the "Created By" header — never as approvers.
     */
    private static void buildSironixProgress(Progress p, Event__c evt, ProcessInstance pi) {
        List<String> labels;
        List<String> approvers;
        if (evt.Applicable_Vertical__c == 'IB (Sironix)') {
            labels    = new List<String>{ 'L1', 'L2', 'L3' };
            approvers = new List<String>{ 'Dr. Deepak', 'Amit Tandon', 'Dr. Ashok' };
        } else { // 'Sironix' — Domestic
            labels    = new List<String>{ 'L1', 'L2', 'L3', 'L4' };
            approvers = new List<String>{ 'Santosh', 'Dr. Deepak', 'Amit Tandon', 'Dr. Ashok' };
        }
        buildCanonicalProgress(p, pi, 'Created By',
            (evt.Owner != null ? evt.Owner.Name : 'Owner'), labels, approvers);
    }

    private static void addSubmittedStep(Progress p, Event__c evt, Boolean done, Id submitterId) {
        Step st = new Step();
        st.label = done ? 'Submitted' : 'Submit (pending)';
        st.status = done ? 'submitted' : 'not_started';
        st.iconName = 'utility:upload';
        st.variantClass = done ? 'slds-text-color_default' : 'slds-text-color_weak';
        st.approverName = evt.Owner != null ? evt.Owner.Name : 'Owner';
        p.steps.add(st);
    }

    private static void emitPlaceholder(Progress p, LevelInfo lv, String status) {
        Step st = new Step();
        if (lv.userId == null) {
            st.label = 'L' + lv.levelNum + ' (Skipped)';
            st.status = 'skipped';
            st.iconName = 'utility:routing_offline';
            st.variantClass = 'slds-text-color_weak';
            st.approverName = 'No approver — will auto-skip';
        } else {
            st.label = 'L' + lv.levelNum + ' (Not started)';
            st.status = status;
            st.iconName = 'utility:routing_offline';
            st.variantClass = 'slds-text-color_weak';
            st.approverName = lv.userName != null ? lv.userName : 'TBD';
        }
        p.steps.add(st);
    }
}