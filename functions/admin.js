"use strict";

// ===================================================
// NUBIFY ADMINISTRATION (server side)
//
// nubifyAdminSetupRoles: the Super Admin asks the server
// to write the default CONFIDENTIAL restrictions of the
// built-in administrative roles into adminRolesPrivate.
// The text lives only here and in that collection (which
// only the Super Admin can read), so no administrator's
// phone ever receives it. Existing text written by the
// Super Admin is never overwritten.
// ===================================================

const {onCall, HttpsError} = require("firebase-functions/v2/https");
const {logger} = require("firebase-functions");
const {getFirestore, FieldValue} = require("firebase-admin/firestore");

const REGION = "europe-west1";
const SUPER_ADMIN_UID = "kLMNyzE7q9eoatfHuZrXZ7sb7vb2";

const COMMON = [
  "Cannot change their own role, permissions or appointment status.",
  "Cannot appoint, promote or remove other administrators.",
  "Cannot assign or remove Gold or Green badges.",
  "Cannot act on the Super Admin's account or content.",
  "Cannot read confidential role information or other administrators' notes.",
  "Cannot export personal data outside Nubify.",
];

const DEFAULTS = {
  moderator: {
    explicitRestrictions: [
      ...COMMON,
      "Cannot ban accounts unless the ban permission was granted individually.",
      "Cannot read private chat messages.",
      "Cannot remove content without a report or a clear guideline violation.",
    ],
    prohibitedActions: [
      "Moderating content involving themselves, friends or relatives.",
      "Reversing another moderator's decision without escalating.",
      "Sharing reporter identities with the reported person.",
    ],
    internalSecurityNotes: "Moderation actions are logged with the moderator's id; review removal patterns monthly.",
    internalRiskConsiderations: "Risk of biased moderation and of reporter identity leaks.",
    confidentialPermissionNotes: "Grant moderation.ban only to experienced moderators after review.",
    approvalRequirements: "Bans and suspensions longer than 7 days need Super Admin review.",
  },
  verification_officer: {
    explicitRestrictions: [
      ...COMMON,
      "Can only give the Blue badge; never Green or Gold.",
      "Cannot verify their own account or accounts of people they know personally.",
      "Cannot keep copies of submitted identity documents.",
    ],
    prohibitedActions: [
      "Approving applications that do not meet the published Blue rules.",
      "Sharing applicants' personal information.",
    ],
    internalSecurityNotes: "Watch for repeated approvals of new accounts in short periods.",
    internalRiskConsiderations: "Fraudulent identities and badge selling.",
    confidentialPermissionNotes: "verification.revoke and verification.configure stay with the Super Admin by default.",
    approvalRequirements: "Suspicious applications must be escalated, not decided alone.",
  },
  marketplace_manager: {
    explicitRestrictions: [
      ...COMMON,
      "Cannot edit a seller's listing text or prices.",
      "Cannot contact buyers or sellers outside official Nubify channels.",
      "Cannot list, buy or promote items while acting as manager.",
    ],
    prohibitedActions: [
      "Approving listings for prohibited products or services.",
      "Favouring particular sellers.",
    ],
    internalSecurityNotes: "Removals and restorations are logged; compare with marketplace reports.",
    internalRiskConsiderations: "Fraud, conflicts of interest with sellers.",
    confidentialPermissionNotes: "market.restore only after a documented mistake.",
    approvalRequirements: "Suspected fraud must be escalated to the Super Admin.",
  },
  content_manager: {
    explicitRestrictions: [
      ...COMMON,
      "Cannot edit or delete students' own posts.",
      "Cannot pin more than three posts globally or beyond the allowed duration.",
      "Cannot publish announcements to all users without the publish permission.",
    ],
    prohibitedActions: [
      "Publishing political, commercial or personal promotion as official content.",
      "Using the official account for private conversations.",
    ],
    internalSecurityNotes: "Official account access is shared; log every publication.",
    internalRiskConsiderations: "Reputational risk from wrong or unapproved official content.",
    confidentialPermissionNotes: "content.delete for official content only.",
    approvalRequirements: "Platform-wide announcements need Super Admin approval.",
  },
  educational_manager: {
    explicitRestrictions: [
      ...COMMON,
      "Cannot publish decks that have not been checked for accuracy.",
      "Cannot upload copyrighted audio without permission.",
    ],
    prohibitedActions: ["Deleting published decks that students are using without notice."],
    internalSecurityNotes: "Keep drafts unpublished until reviewed.",
    internalRiskConsiderations: "Wrong translations or transliterations misleading students.",
    confidentialPermissionNotes: "edu.delete is not part of the default role.",
    approvalRequirements: "Disputed material must be escalated.",
  },
  campus_map_manager: {
    explicitRestrictions: [
      ...COMMON,
      "Cannot add private homes or non-campus personal locations.",
      "Cannot delete places without the delete permission.",
    ],
    prohibitedActions: ["Publishing unverified coordinates for emergency or medical locations."],
    internalSecurityNotes: "Verify coordinates on site before publishing.",
    internalRiskConsiderations: "Students navigating to wrong places.",
    confidentialPermissionNotes: "map.delete is not part of the default role.",
    approvalRequirements: "Uncertain location information must be escalated.",
  },
  ai_analytics_manager: {
    explicitRestrictions: [
      ...COMMON,
      "Can see aggregated usage only, unless individual usage was granted separately.",
      "Cannot read students' study content or uploaded files.",
      "Cannot change AI models, limits or keys.",
    ],
    prohibitedActions: ["Identifying individual students in shared reports."],
    internalSecurityNotes: "Individual usage access (ai.individual) is exceptional and logged.",
    internalRiskConsiderations: "Student privacy.",
    confidentialPermissionNotes: "ai.configure stays with the Super Admin.",
    approvalRequirements: "Exports of usage data need Super Admin approval.",
  },
  community_support_manager: {
    explicitRestrictions: [
      ...COMMON,
      "Cannot change account passwords, emails or login details.",
      "Cannot suspend or ban accounts.",
    ],
    prohibitedActions: ["Promising outcomes that only the Super Admin can decide."],
    internalSecurityNotes: "Never ask users for passwords or codes.",
    internalRiskConsiderations: "Social engineering of account recovery.",
    confidentialPermissionNotes: "Support access is read-mostly by design.",
    approvalRequirements: "Account recovery requests must be escalated.",
  },
  communications_manager: {
    explicitRestrictions: [
      ...COMMON,
      "Cannot send notifications to all users without the send permission.",
      "Cannot target individual students with announcements.",
    ],
    prohibitedActions: ["Sending promotional or personal messages as Nubify."],
    internalSecurityNotes: "Every notification send is logged with its audience.",
    internalRiskConsiderations: "Notification spam harming user trust.",
    confidentialPermissionNotes: "comms.notify is granted per campaign.",
    approvalRequirements: "Platform-wide notifications need Super Admin approval.",
  },
};

exports.nubifyAdminSetupRoles = onCall({region: REGION}, async (request) => {
  if (!request.auth || request.auth.uid !== SUPER_ADMIN_UID) {
    throw new HttpsError("permission-denied", "You are not authorized to perform this action.");
  }
  const db = getFirestore();
  let written = 0;
  for (const [roleId, defaults] of Object.entries(DEFAULTS)) {
    const ref = db.collection("adminRolesPrivate").doc(roleId);
    const snap = await ref.get();
    const existing = snap.exists ? snap.data() : {};
    const update = {};
    for (const [key, value] of Object.entries(defaults)) {
      const current = existing[key];
      const empty = current === undefined || current === null ||
        (Array.isArray(current) && current.length === 0) ||
        (typeof current === "string" && current.trim() === "");
      if (empty) update[key] = value;
    }
    if (Object.keys(update).length > 0) {
      update.updatedAt = FieldValue.serverTimestamp();
      update.updatedBy = "server-defaults";
      await ref.set(update, {merge: true});
      written++;
    }
  }
  await db.collection("adminAudit").add({
    actorUid: SUPER_ADMIN_UID,
    actorName: "Super Admin",
    actorRole: "Super Admin",
    action: "role.restrictions.update",
    targetType: "role",
    targetId: "built-in",
    targetName: "Built-in roles (defaults)",
    details: `${written} roles received default restrictions`,
    outcome: "done",
    createdAt: FieldValue.serverTimestamp(),
  });
  logger.info("Admin role defaults", {written});
  return {written};
});
