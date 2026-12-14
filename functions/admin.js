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
//
// nubifyAdminAction: every privileged dashboard action
// (account status, Blue badge, appointments, roles,
// confidential restrictions, Blue rules). The server
// checks the caller's CURRENT appointment immediately
// before acting, reads the previous values itself (never
// trusting the phone) and writes the audit record.
//
// nubifyAdminDailyStats: once a day (Cairo time) stores
// each finished day's totals in adminDailyStats, so the
// dashboard charts read a few small documents instead of
// counting large collections every time they open.
// ===================================================

const liveSpacesRules = require("./live_spaces_rules");
const {onCall, HttpsError} = require("firebase-functions/v2/https");
const {onSchedule} = require("firebase-functions/v2/scheduler");
const {logger} = require("firebase-functions");
const {getFirestore, FieldValue, Timestamp, AggregateField} = require("firebase-admin/firestore");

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
      "Restoring listings for prohibited products or services.",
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
    category: "role",
    targetType: "role",
    targetId: "built-in",
    targetName: "Built-in roles (defaults)",
    details: `${written} roles received default restrictions`,
    before: null,
    after: null,
    outcome: "done",
    confidential: true,
    source: "server",
    createdAt: FieldValue.serverTimestamp(),
  });
  logger.info("Admin role defaults", {written});
  return {written};
});

// ===================================================
// PRIVILEGED ACTIONS (nubifyAdminAction)
// ===================================================

const NOT_AUTHORIZED = "You are not authorized to perform this action.";
const ACCOUNT_STATUSES = ["active", "restricted", "suspended", "banned"];
const APPOINTMENT_STATUSES = ["active", "suspended", "inactive", "revoked"];
const APPOINTMENT_LABELS = {active: "Active", suspended: "Suspended", inactive: "Inactive", revoked: "Appointment revoked"};
const PERMISSION_KEY = /^[a-z_]{2,30}\.[a-z_]{2,40}$/;
const ROLE_ID = /^[a-z0-9_]{2,80}$/;
const CONFIDENTIAL_LISTS = ["explicitRestrictions", "prohibitedActions"];
const CONFIDENTIAL_TEXTS = [
  "internalSecurityNotes",
  "internalRiskConsiderations",
  "confidentialPermissionNotes",
  "approvalRequirements",
  "internalInstructions",
];

function deny() {
  throw new HttpsError("permission-denied", NOT_AUTHORIZED);
}

function invalid(message) {
  throw new HttpsError("invalid-argument", message);
}

// "failed-precondition", never "not-found": the app reads
// "not-found" as "this function is not deployed yet".
function refuse(message) {
  throw new HttpsError("failed-precondition", message);
}

function text(value, max) {
  return String(value === undefined || value === null ? "" : value).trim().slice(0, max);
}

function lines(value, maxItems, maxLength) {
  if (!Array.isArray(value)) return [];
  return value.map((v) => text(v, maxLength)).filter((v) => v.length > 0).slice(0, maxItems);
}

function permissionList(value) {
  return [...new Set(lines(value, 200, 80).filter((p) => PERMISSION_KEY.test(p)))].sort();
}

function personName(user) {
  const full = text(user.fullName, 120);
  if (full) return full;
  const username = text(user.username, 60);
  return username ? `@${username}` : "";
}

function can(actor, permission) {
  return actor.superAdmin || actor.permissions.includes(permission);
}

// Who is asking, read fresh right now (never from the phone).
async function loadActor(db, uid) {
  const userSnap = await db.collection("users").doc(uid).get();
  const user = userSnap.exists ? userSnap.data() : {};
  if (uid === SUPER_ADMIN_UID) {
    return {
      uid,
      superAdmin: true,
      name: personName(user) || "Super Admin",
      roleId: "super_admin",
      roleTitle: "Super Admin",
      permissions: [],
    };
  }
  if ((user.accountStatus || "active") !== "active") return null;
  const snap = await db.collection("adminAppointments").doc(uid).get();
  if (!snap.exists) return null;
  const appointment = snap.data();
  if (appointment.status !== "active") return null;
  return {
    uid,
    superAdmin: false,
    name: personName(user),
    roleId: text(appointment.roleId, 80),
    roleTitle: text(appointment.roleTitle, 120),
    permissions: Array.isArray(appointment.permissions) ? appointment.permissions.map(String) : [],
  };
}

function auditEntry(actor, entry) {
  return {
    actorUid: actor.uid,
    actorName: actor.name,
    actorRole: actor.roleTitle,
    action: entry.action,
    category: entry.action.split(".")[0],
    targetType: entry.targetType,
    targetId: entry.targetId,
    targetName: entry.targetName || "",
    details: entry.details || "",
    before: entry.before === undefined ? null : entry.before,
    after: entry.after === undefined ? null : entry.after,
    outcome: "done",
    confidential: entry.confidential === true,
    source: "server",
    createdAt: FieldValue.serverTimestamp(),
  };
}

// A confidential change: the ordinary log only says that it
// happened; the old and new text go to adminAuditPrivate,
// which only the Super Admin (and authorised top-level
// administrators, never about themselves) can read.
function logConfidential(tx, db, actor, entry) {
  const ref = db.collection("adminAudit").doc();
  tx.set(ref, auditEntry(actor, {
    action: entry.action,
    targetType: entry.targetType,
    targetId: entry.targetId,
    targetName: entry.targetName,
    details: entry.details,
    confidential: true,
  }));
  tx.set(db.collection("adminAuditPrivate").doc(ref.id), {
    action: entry.action,
    targetType: entry.targetType,
    targetId: entry.targetId,
    before: entry.before,
    after: entry.after,
    createdAt: FieldValue.serverTimestamp(),
  });
}

// Only the Super Admin acts on active officials' accounts.
async function guardOfficial(tx, db, actor, uid) {
  if (actor.superAdmin) return;
  const snap = await tx.get(db.collection("adminAppointments").doc(uid));
  if (snap.exists && snap.data().status === "active") deny();
}

async function setAccountStatus(db, actor, data) {
  const uid = text(data.uid, 128);
  const status = text(data.status, 20);
  const reason = text(data.reason, 500);
  if (!uid || !ACCOUNT_STATUSES.includes(status)) invalid("Choose a valid account status.");
  if (uid === SUPER_ADMIN_UID || uid === actor.uid) deny();
  const allowed =
    status === "active" ? can(actor, "users.reactivate") :
    status === "restricted" ? can(actor, "moderation.restrict") || can(actor, "users.suspend") :
    status === "suspended" ? can(actor, "users.suspend") || can(actor, "moderation.suspend") :
    can(actor, "users.ban") || can(actor, "moderation.ban");
  if (!allowed) deny();

  return db.runTransaction(async (tx) => {
    const ref = db.collection("users").doc(uid);
    const snap = await tx.get(ref);
    if (!snap.exists) refuse("This account no longer exists.");
    await guardOfficial(tx, db, actor, uid);
    const user = snap.data();
    const auditRef = db.collection("adminAudit").doc();
    tx.set(auditRef, auditEntry(actor, {
      action: `user.status.${status}`,
      targetType: "user",
      targetId: uid,
      targetName: personName(user),
      details: reason,
      before: user.accountStatus || "active",
      after: status,
    }));
    tx.update(ref, {accountStatus: status, accountStatusReason: reason, adminActionId: auditRef.id});
    return {auditId: auditRef.id};
  });
}

async function setBlueBadge(db, actor, data) {
  const uid = text(data.uid, 128);
  const give = data.give === true;
  const reason = text(data.reason, 500);
  if (!uid) invalid("Choose an account.");
  if (uid === SUPER_ADMIN_UID || uid === actor.uid) deny();
  if (!can(actor, give ? "badges.blue_assign" : "badges.blue_revoke")) deny();

  const given = await db.runTransaction(async (tx) => {
    const ref = db.collection("users").doc(uid);
    const snap = await tx.get(ref);
    if (!snap.exists) refuse("This account no longer exists.");
    await guardOfficial(tx, db, actor, uid);
    const user = snap.data();
    const current = text(user.verifiedBadge, 10);
    if (current === "green" || current === "gold") refuse("Officials keep the badge of their appointment.");
    if (give && current === "blue") refuse("This account already has the Blue badge.");
    if (!give && current !== "blue") refuse("This account does not have the Blue badge.");
    const auditRef = db.collection("adminAudit").doc();
    tx.set(auditRef, auditEntry(actor, {
      action: give ? "badge.blue.assign" : "badge.blue.revoke",
      targetType: "user",
      targetId: uid,
      targetName: personName(user),
      details: reason,
      before: current || null,
      after: give ? "blue" : null,
    }));
    tx.update(ref, {verifiedBadge: give ? "blue" : null, adminActionId: auditRef.id});
    return {auditId: auditRef.id};
  });
  if (give) {
    await notify(db, uid, "badgeBlue", "gave you the Blue verification badge.");
  }
  return given;
}

// Appoint, re-appoint, change permissions or status.
async function saveAppointment(db, actor, data) {
  if (!actor.superAdmin) deny();
  const uid = text(data.uid, 128);
  const roleId = text(data.roleId, 80);
  const status = text(data.status, 20);
  if (!uid) invalid("Choose the person first.");
  if (uid === SUPER_ADMIN_UID) deny();
  if (!ROLE_ID.test(roleId) || roleId === "super_admin") invalid("Choose a valid role.");
  if (!APPOINTMENT_STATUSES.includes(status)) invalid("Choose a valid status.");
  const permissions = permissionList(data.permissions);
  const reportsTo = text(data.reportsTo, 120) || "Super Admin";
  // null = leave the confidential notes as they are.
  const notes = data.notes === undefined || data.notes === null ? null : text(data.notes, 4000);

  const saved = await db.runTransaction(async (tx) => {
    const userRef = db.collection("users").doc(uid);
    const appointmentRef = db.collection("adminAppointments").doc(uid);
    const notesRef = db.collection("adminAppointmentsPrivate").doc(uid);
    const roleRef = db.collection("adminRoles").doc(roleId);
    const [userSnap, previousSnap, notesSnap, roleSnap] = await tx.getAll(userRef, appointmentRef, notesRef, roleRef);
    if (!userSnap.exists) refuse("This account no longer exists.");
    const user = userSnap.data();
    const previous = previousSnap.exists ? previousSnap.data() : null;

    // The role's public description: the saved one wins; a
    // built-in role that was never edited comes from the app.
    const saved = roleSnap.exists ? roleSnap.data() : null;
    if (saved && saved.status === "inactive" && (!previous || previous.roleId !== roleId)) {
      refuse("This role cannot be assigned right now.");
    }
    const role = {
      title: text(saved ? saved.title : data.roleTitle, 120),
      purpose: text(saved ? saved.purpose : data.purpose, 1000),
      responsibilities: lines(saved ? saved.responsibilities : data.responsibilities, 40, 400),
      greenBadge: saved ? saved.greenBadge !== false : data.greenBadge !== false,
    };
    if (!role.title) invalid("Choose a valid role.");

    const auditRef = db.collection("adminAudit").doc();
    tx.set(appointmentRef, {
      uid,
      fullName: text(user.fullName, 120),
      username: text(user.username, 60),
      photoUrl: text(user.photoUrl, 2000),
      roleId,
      roleTitle: role.title,
      purpose: role.purpose,
      reportsTo,
      responsibilities: role.responsibilities,
      permissions,
      status,
      appointedAt: previous && previous.appointedAt ? previous.appointedAt : FieldValue.serverTimestamp(),
      appointedBy: previous && previous.appointedBy ? previous.appointedBy : actor.uid,
      updatedBy: actor.uid,
      lastPermissionUpdate: FieldValue.serverTimestamp(),
    });
    tx.set(auditRef, auditEntry(actor, {
      action: previous ? "admin.update" : "admin.appoint",
      targetType: "appointment",
      targetId: uid,
      targetName: personName(user),
      details: `${role.title} · ${APPOINTMENT_LABELS[status]}`,
      before: previous ? {
        role: text(previous.roleTitle, 120),
        status: text(previous.status, 20),
        permissions: Array.isArray(previous.permissions) ? previous.permissions.map(String).sort() : [],
        reportsTo: text(previous.reportsTo, 120),
      } : null,
      after: {role: role.title, status, permissions, reportsTo},
    }));

    // The Green badge follows an active official appointment.
    const currentBadge = text(user.verifiedBadge, 10);
    const wantGreen = status === "active" && role.greenBadge;
    if (wantGreen && currentBadge !== "green") {
      tx.update(userRef, {verifiedBadge: "green", adminActionId: auditRef.id});
    } else if (!wantGreen && currentBadge === "green") {
      tx.update(userRef, {verifiedBadge: null, adminActionId: auditRef.id});
    }

    if (notes !== null) {
      const oldNotes = notesSnap.exists ? text(notesSnap.data().notes, 4000) : "";
      if (notes !== oldNotes) {
        tx.set(notesRef, {notes, updatedAt: FieldValue.serverTimestamp(), updatedBy: actor.uid});
        logConfidential(tx, db, actor, {
          action: "admin.notes.update",
          targetType: "appointment",
          targetId: uid,
          targetName: personName(user),
          details: "Confidential notes about this administrator changed",
          before: oldNotes,
          after: notes,
        });
      }
    }
    return {
      auditId: auditRef.id,
      roleTitle: role.title,
      // Tell them when they join, change role or come back.
      tellRole: status === "active" &&
        (!previous || previous.roleId !== roleId || previous.status !== "active"),
      newlyGreen: wantGreen && currentBadge !== "green",
    };
  });
  if (saved.tellRole) {
    await notify(db, uid, "adminRole", "You are now on the Nubify team as {role}.",
        {params: {role: saved.roleTitle}});
  }
  if (saved.newlyGreen) {
    await notify(db, uid, "badgeGreen", "gave you the Green verification badge.");
  }
  return {auditId: saved.auditId};
}

// Create or edit a role; its confidential part separately.
async function saveRole(db, actor, data) {
  if (!actor.superAdmin) deny();
  const roleId = text(data.roleId, 80);
  if (!ROLE_ID.test(roleId) || roleId === "super_admin") invalid("Give the role a valid name.");
  const input = data.role && typeof data.role === "object" ? data.role : {};
  const role = {
    title: text(input.title, 120),
    purpose: text(input.purpose, 1000),
    reportsTo: text(input.reportsTo, 120) || "Super Admin",
    responsibilities: lines(input.responsibilities, 40, 400),
    permissions: permissionList(input.permissions),
    status: input.status === "inactive" ? "inactive" : "active",
    builtIn: input.builtIn === true,
    greenBadge: input.greenBadge !== false,
  };
  if (!role.title || !role.purpose) invalid("Give the role a name and a purpose.");
  let confidential = null;
  if (data.confidential && typeof data.confidential === "object") {
    confidential = {};
    for (const key of CONFIDENTIAL_LISTS) confidential[key] = lines(data.confidential[key], 60, 600);
    for (const key of CONFIDENTIAL_TEXTS) confidential[key] = text(data.confidential[key], 4000);
  }

  return db.runTransaction(async (tx) => {
    const publicRef = db.collection("adminRoles").doc(roleId);
    const privateRef = db.collection("adminRolesPrivate").doc(roleId);
    const [publicSnap, privateSnap] = await tx.getAll(publicRef, privateRef);
    const old = publicSnap.exists ? publicSnap.data() : null;
    const auditRef = db.collection("adminAudit").doc();
    tx.set(publicRef, {...role, updatedAt: FieldValue.serverTimestamp(), updatedBy: actor.uid}, {merge: true});
    tx.set(auditRef, auditEntry(actor, {
      action: data.isNew === true && !old ? "role.create" : "role.update",
      targetType: "role",
      targetId: roleId,
      targetName: role.title,
      before: old ? {
        title: text(old.title, 120),
        status: text(old.status, 20) || "active",
        permissions: Array.isArray(old.permissions) ? old.permissions.map(String).sort() : [],
      } : null,
      after: {title: role.title, status: role.status, permissions: role.permissions},
    }));

    if (confidential) {
      const previous = privateSnap.exists ? privateSnap.data() : {};
      const before = {};
      const after = {};
      for (const key of CONFIDENTIAL_LISTS) {
        const was = lines(previous[key], 60, 600);
        if (JSON.stringify(was) !== JSON.stringify(confidential[key])) {
          before[key] = was;
          after[key] = confidential[key];
        }
      }
      for (const key of CONFIDENTIAL_TEXTS) {
        const was = text(previous[key], 4000);
        if (was !== confidential[key]) {
          before[key] = was;
          after[key] = confidential[key];
        }
      }
      if (Object.keys(after).length > 0) {
        tx.set(privateRef, {...confidential, updatedAt: FieldValue.serverTimestamp(), updatedBy: actor.uid}, {merge: true});
        logConfidential(tx, db, actor, {
          action: "role.restrictions.update",
          targetType: "role",
          targetId: roleId,
          targetName: role.title,
          details: "Confidential restrictions changed",
          before,
          after,
        });
      }
    }
    return {auditId: auditRef.id};
  });
}

async function saveBlueRules(db, actor, data) {
  if (!can(actor, "verification.configure")) deny();
  const input = data.rules && typeof data.rules === "object" ? data.rules : {};
  const number = (value, fallback) => {
    const n = Number(value);
    return Number.isFinite(n) ? Math.max(0, Math.min(100000, Math.round(n))) : fallback;
  };
  const rules = {
    minAccountAgeDays: number(input.minAccountAgeDays, 30),
    minPosts: number(input.minPosts, 5),
    minFollowers: number(input.minFollowers, 10),
    requireProfileComplete: input.requireProfileComplete !== false,
    requireGoodStanding: input.requireGoodStanding !== false,
  };

  return db.runTransaction(async (tx) => {
    const ref = db.collection("platformConfig").doc("verification");
    const snap = await tx.get(ref);
    const old = snap.exists ? snap.data() : null;
    const auditRef = db.collection("adminAudit").doc();
    tx.set(ref, {...rules, updatedAt: FieldValue.serverTimestamp(), updatedBy: actor.uid}, {merge: true});
    tx.set(auditRef, auditEntry(actor, {
      action: "config.verification.update",
      targetType: "config",
      targetId: "verification",
      targetName: "Blue badge rules",
      before: old ? {
        minAccountAgeDays: old.minAccountAgeDays ?? null,
        minPosts: old.minPosts ?? null,
        minFollowers: old.minFollowers ?? null,
        requireProfileComplete: old.requireProfileComplete ?? null,
        requireGoodStanding: old.requireGoodStanding ?? null,
      } : null,
      after: rules,
    }));
    return {auditId: auditRef.id};
  });
}

// ===================================================
// GLOBAL PINNED POSTS ("Pinned by Nubify")
//
// globalPins/{postId}: one record per pinned post (the
// post itself is never copied). At most three are active
// at once; each has an end date. Only the server writes.
// ===================================================

const MAX_GLOBAL_PINS = 3;
const PIN_DAYS = [1, 3, 7, 14, 30];
const DAY = 24 * 3600000;

function postLabel(post) {
  const who = text(post.fullName, 80) || (post.username ? `@${text(post.username, 40)}` : "");
  const caption = text(post.caption, 60);
  return [who, caption].filter((v) => v).join(": ");
}

function pinDays(value) {
  const days = Math.round(Number(value));
  if (!PIN_DAYS.includes(days)) invalid("Choose how long the post stays pinned.");
  return days;
}

function pinPostId(value) {
  const postId = text(value, 200);
  if (!postId || postId.includes("/")) invalid("Choose a post.");
  return postId;
}

function millisOf(value) {
  return value && typeof value.toMillis === "function" ? value.toMillis() : 0;
}

async function pinPost(db, actor, data) {
  if (!can(actor, "content.pin")) deny();
  const postId = pinPostId(data.postId);
  const days = pinDays(data.days);

  const pinned = await db.runTransaction(async (tx) => {
    const now = Date.now();
    const postRef = db.collection("posts").doc(postId);
    const pinRef = db.collection("globalPins").doc(postId);
    const [postSnap, pinSnap] = await tx.getAll(postRef, pinRef);
    const activeSnap = await tx.get(db.collection("globalPins").where("expiresAt", ">", Timestamp.fromMillis(now)));
    if (!postSnap.exists) refuse("This post no longer exists.");
    const post = postSnap.data();
    if (post.isHidden === true || post.isRootHidden === true) refuse("Hidden posts cannot be pinned.");
    if (pinSnap.exists && millisOf(pinSnap.data().expiresAt) > now) {
      refuse("This post is already pinned. Change how long it stays pinned in the dashboard.");
    }
    const others = activeSnap.docs.filter((d) => d.id !== postId);
    if (others.length >= MAX_GLOBAL_PINS) {
      refuse(`Up to ${MAX_GLOBAL_PINS} posts can be pinned at once. Unpin one first.`);
    }
    const expiresAt = now + days * DAY;
    const auditRef = db.collection("adminAudit").doc();
    tx.set(pinRef, {
      postId,
      postOwnerUid: text(post.uid, 128),
      pinnedBy: actor.uid,
      pinnedByName: actor.name,
      pinnedAt: FieldValue.serverTimestamp(),
      expiresAt: Timestamp.fromMillis(expiresAt),
      days,
      auditId: auditRef.id,
    });
    tx.set(auditRef, auditEntry(actor, {
      action: "content.pin",
      targetType: "post",
      targetId: postId,
      targetName: postLabel(post),
      details: `Pinned for everyone for ${days} day${days === 1 ? "" : "s"}`,
      before: null,
      after: {pinnedUntil: new Date(expiresAt).toISOString(), days},
    }));
    return {auditId: auditRef.id, ownerUid: text(post.uid, 128)};
  });
  if (pinned.ownerUid && pinned.ownerUid !== actor.uid) {
    await notify(db, pinned.ownerUid, "postPinned", "pinned your post for everyone to see.",
        {postId});
  }
  return {auditId: pinned.auditId};
}

async function updatePin(db, actor, data) {
  if (!can(actor, "content.pin")) deny();
  const postId = pinPostId(data.postId);
  const days = pinDays(data.days);

  return db.runTransaction(async (tx) => {
    const now = Date.now();
    const pinRef = db.collection("globalPins").doc(postId);
    const postRef = db.collection("posts").doc(postId);
    const [pinSnap, postSnap] = await tx.getAll(pinRef, postRef);
    if (!pinSnap.exists || millisOf(pinSnap.data().expiresAt) <= now) {
      refuse("This post is not pinned any more. Pin it again from its menu.");
    }
    const old = millisOf(pinSnap.data().expiresAt);
    const expiresAt = now + days * DAY;
    const auditRef = db.collection("adminAudit").doc();
    tx.update(pinRef, {expiresAt: Timestamp.fromMillis(expiresAt), days, updatedBy: actor.uid});
    tx.set(auditRef, auditEntry(actor, {
      action: "content.pin.update",
      targetType: "post",
      targetId: postId,
      targetName: postSnap.exists ? postLabel(postSnap.data()) : "",
      details: `Now pinned for ${days} day${days === 1 ? "" : "s"} from today`,
      before: {pinnedUntil: new Date(old).toISOString()},
      after: {pinnedUntil: new Date(expiresAt).toISOString(), days},
    }));
    return {auditId: auditRef.id};
  });
}

async function unpinPost(db, actor, data) {
  if (!can(actor, "content.unpin")) deny();
  const postId = pinPostId(data.postId);

  return db.runTransaction(async (tx) => {
    const pinRef = db.collection("globalPins").doc(postId);
    const postRef = db.collection("posts").doc(postId);
    const [pinSnap, postSnap] = await tx.getAll(pinRef, postRef);
    if (!pinSnap.exists) refuse("This post is not pinned.");
    const old = millisOf(pinSnap.data().expiresAt);
    const auditRef = db.collection("adminAudit").doc();
    tx.delete(pinRef);
    tx.set(auditRef, auditEntry(actor, {
      action: "content.unpin",
      targetType: "post",
      targetId: postId,
      // A deleted post can still be unpinned.
      targetName: postSnap.exists ? postLabel(postSnap.data()) : "Deleted post",
      before: {pinnedUntil: old ? new Date(old).toISOString() : null},
      after: null,
    }));
    return {auditId: auditRef.id};
  });
}

async function refreshDailyStats(db, actor) {
  if (!actor.superAdmin) deny();
  // eslint-disable-next-line no-use-before-define
  const written = await fillDailyStats(db, DAILY_STATS_DAYS);
  return {written};
}

const OPERATIONS = new Map([
  ["setAccountStatus", setAccountStatus],
  ["setBlueBadge", setBlueBadge],
  ["saveAppointment", saveAppointment],
  ["saveRole", saveRole],
  ["saveBlueRules", saveBlueRules],
  ["refreshDailyStats", refreshDailyStats],
  ["pinPost", pinPost],
  ["updatePin", updatePin],
  ["unpinPost", unpinPost],
]);

// 120 s: the activity ranking counts many things per person.
exports.nubifyAdminAction = onCall({region: REGION, timeoutSeconds: 120}, async (request) => {
  if (!request.auth) deny();
  const data = request.data && typeof request.data === "object" ? request.data : {};
  const op = text(data.op, 40);
  const run = OPERATIONS.get(op);
  if (!run) invalid("Unknown action.");
  const db = getFirestore();
  // Authorization is checked now, right before acting.
  const actor = await loadActor(db, request.auth.uid);
  if (!actor) deny();
  try {
    const result = await run(db, actor, data);
    logger.info("Admin action", {op, actor: actor.uid, auditId: result.auditId || ""});
    return {ok: true, ...result};
  } catch (error) {
    if (error instanceof HttpsError) throw error;
    logger.error("Admin action failed", {op, actor: actor.uid, error: String(error)});
    throw new HttpsError("internal", "Could not save. Please try again.");
  }
});

// ===================================================
// DAILY TOTALS (Africa/Cairo days) for the dashboard
// ===================================================

const CAIRO = "Africa/Cairo";
const HOUR = 3600000;
const DAILY_STATS_DAYS = 35;
const cairoFormat = new Intl.DateTimeFormat("en-CA", {
  timeZone: CAIRO,
  hourCycle: "h23",
  year: "numeric",
  month: "2-digit",
  day: "2-digit",
  hour: "2-digit",
  minute: "2-digit",
  second: "2-digit",
});

function cairoWall(ms) {
  const parts = Object.fromEntries(cairoFormat.formatToParts(new Date(ms)).map((p) => [p.type, p.value]));
  return {
    year: Number(parts.year),
    month: Number(parts.month),
    day: Number(parts.day),
    hour: Number(parts.hour),
    minute: Number(parts.minute),
    second: Number(parts.second),
  };
}

function cairoOffsetHours(ms) {
  const w = cairoWall(ms);
  const asUtc = Date.UTC(w.year, w.month - 1, w.day, w.hour, w.minute, w.second);
  return Math.round((asUtc - Math.floor(ms / 1000) * 1000) / HOUR);
}

// The real moment the Cairo clock first reads that date at
// 00:00 (out-of-range days roll over, like Date.UTC).
function cairoDayStart(year, month, day) {
  const wall = Date.UTC(year, month - 1, day);
  const summer = wall - 3 * HOUR;
  if (cairoOffsetHours(summer) === 3) return summer;
  return wall - 2 * HOUR;
}

function cairoDayKey(ms) {
  const w = cairoWall(ms);
  return `${w.year}-${String(w.month).padStart(2, "0")}-${String(w.day).padStart(2, "0")}`;
}

async function countBetween(db, collection, field, start, end) {
  const snap = await db.collection(collection)
    .where(field, ">=", Timestamp.fromMillis(start))
    .where(field, "<", Timestamp.fromMillis(end))
    .count()
    .get();
  return snap.data().count;
}

// Yesterday is always counted again; older days only when
// missing (so the first run fills the last five weeks).
async function fillDailyStats(db, days) {
  const today = cairoWall(Date.now());
  let written = 0;
  for (let i = 1; i <= days; i++) {
    const start = cairoDayStart(today.year, today.month, today.day - i);
    const end = cairoDayStart(today.year, today.month, today.day - i + 1);
    const key = cairoDayKey(start);
    const ref = db.collection("adminDailyStats").doc(key);
    if (i > 1 && (await ref.get()).exists) continue;
    const [newUsers, posts, reports, activeUsers] = await Promise.all([
      countBetween(db, "users", "createdAt", start, end),
      countBetween(db, "posts", "createdAt", start, end),
      countBetween(db, "reports", "createdAt", start, end),
      db.collection("userActivity").where("day", "==", key).count().get().then((s) => s.data().count),
    ]);
    await ref.set({
      day: key,
      newUsers,
      activeUsers,
      posts,
      reports,
      timeZone: CAIRO,
      computedAt: FieldValue.serverTimestamp(),
    });
    written++;
  }
  return written;
}

exports.nubifyAdminDailyStats = onSchedule(
  {schedule: "15 0 * * *", timeZone: CAIRO, region: REGION},
  async () => {
    const written = await fillDailyStats(getFirestore(), DAILY_STATS_DAYS);
    logger.info("Admin daily stats", {written});
  },
);


// ===================================================
// REMAINING PHASES (all through nubifyAdminAction)
// ===================================================

const {onDocumentWrittenWithAuthContext} = require("firebase-functions/v2/firestore");
const {getStorage, getDownloadURL} = require("firebase-admin/storage");
const crypto = require("crypto");

function serverNow() {
  return FieldValue.serverTimestamp();
}

function docId(value, label) {
  const id = text(value, 200);
  if (!id || id.includes("/")) invalid(`Choose ${label}.`);
  return id;
}

async function notify(db, receiverId, type, message, extra = {}) {
  if (!receiverId) return;
  const ref = db.collection("notifications").doc();
  await ref.set({
    notificationId: ref.id,
    receiverId,
    senderId: "system",
    type,
    message: text(message, 600),
    postId: null,
    repostPostId: null,
    commentId: null,
    replyId: null,
    storyId: null,
    isRead: false,
    createdAt: Timestamp.now(),
    ...extra,
  });
}

// ---------------------------------------------------
// ESCALATIONS (server-written, so the log is complete)
// ---------------------------------------------------

async function escalate(db, actor, data) {
  const summary = text(data.summary, 1000);
  if (summary.length < 3) invalid("Describe what the Super Admin should look at.");
  const ref = db.collection("adminEscalations").doc();
  const auditRef = db.collection("adminAudit").doc();
  const batch = db.batch();
  batch.set(ref, {
    fromUid: actor.uid,
    fromName: actor.name,
    fromRole: actor.roleTitle,
    category: text(data.category, 40) || "general",
    targetType: text(data.targetType, 40),
    targetId: text(data.targetId, 200),
    summary,
    status: "open",
    createdAt: serverNow(),
  });
  batch.set(auditRef, auditEntry(actor, {
    action: "escalation.create",
    targetType: text(data.targetType, 40) || "escalation",
    targetId: text(data.targetId, 200) || ref.id,
    details: text(data.category, 40),
  }));
  await batch.commit();
  return {auditId: auditRef.id, escalationId: ref.id};
}

async function resolveEscalation(db, actor, data) {
  if (!actor.superAdmin) deny();
  const id = docId(data.id, "a case");
  const resolution = text(data.resolution, 1000);
  return db.runTransaction(async (tx) => {
    const ref = db.collection("adminEscalations").doc(id);
    const snap = await tx.get(ref);
    if (!snap.exists) refuse("This case no longer exists.");
    const auditRef = db.collection("adminAudit").doc();
    tx.update(ref, {status: "resolved", resolution, resolvedAt: serverNow(), resolvedBy: actor.uid});
    tx.set(auditRef, auditEntry(actor, {
      action: "escalation.resolve",
      targetType: "escalation",
      targetId: id,
      details: resolution,
      before: "open",
      after: "resolved",
    }));
    return {auditId: auditRef.id};
  });
}

// ---------------------------------------------------
// IMAGES (honorary photos, official posts, announcements)
// Sent as base64 so the server checks permission first.
// ---------------------------------------------------

const IMAGE_PURPOSES = {
  honorary: "honorary.manage",
  official: "content.create",
  announcement: "comms.create",
};
const IMAGE_TYPES = {"image/jpeg": "jpg", "image/png": "png", "image/webp": "webp"};

async function uploadImage(db, actor, data) {
  const purpose = text(data.purpose, 20);
  const permission = IMAGE_PURPOSES[purpose];
  if (!permission) invalid("Unknown image use.");
  if (!can(actor, permission)) deny();
  const contentType = text(data.contentType, 40);
  const ext = IMAGE_TYPES[contentType];
  if (!ext) invalid("Choose a JPG, PNG or WEBP picture.");
  const buffer = Buffer.from(String(data.base64 || ""), "base64");
  if (buffer.length < 100) invalid("The picture is empty.");
  if (buffer.length > 4 * 1024 * 1024) invalid("The picture must be smaller than 4 MB.");
  const path = `adminMedia/${purpose}/${Date.now()}_${crypto.randomBytes(6).toString("hex")}.${ext}`;
  const file = getStorage().bucket().file(path);
  await file.save(buffer, {contentType, resumable: false, metadata: {cacheControl: "public,max-age=31536000"}});
  const url = await getDownloadURL(file);
  logger.info("Admin image", {purpose, actor: actor.uid, path});
  return {url, path};
}

// ---------------------------------------------------
// HONORARY RECOGNITION (honoraryRecipients)
// ---------------------------------------------------

function honoraryFields(input) {
  return {
    name: text(input.name, 120),
    title: text(input.title, 160),
    description: text(input.description, 1200),
    faculty: text(input.faculty, 160),
    date: text(input.date, 40),
    imageUrl: text(input.imageUrl, 2000),
    avatarUrl: text(input.avatarUrl, 2000),
    published: input.published !== false,
  };
}

async function honorarySave(db, actor, data) {
  if (!can(actor, "honorary.manage")) deny();
  const fields = honoraryFields(data.recipient && typeof data.recipient === "object" ? data.recipient : {});
  if (!fields.name || !fields.title) invalid("Give the recipient a name and a recognition title.");
  const id = data.id ? docId(data.id, "a recipient") : null;
  return db.runTransaction(async (tx) => {
    const col = db.collection("honoraryRecipients");
    const ref = id ? col.doc(id) : col.doc();
    const [snap, last] = await Promise.all([
      tx.get(ref),
      tx.get(col.orderBy("order", "desc").limit(1)),
    ]);
    if (id && !snap.exists) refuse("This recipient no longer exists.");
    const old = snap.exists ? snap.data() : null;
    const order = old ? old.order : (last.docs.length ? Number(last.docs[0].data().order || 0) + 1 : 0);
    const auditRef = db.collection("adminAudit").doc();
    // From now on the app shows this list, not the built-in one.
    tx.set(db.collection("platformConfig").doc("honorary"), {managed: true}, {merge: true});
    tx.set(ref, {
      ...fields,
      order,
      updatedAt: serverNow(),
      updatedBy: actor.uid,
      ...(old ? {} : {createdAt: serverNow(), createdBy: actor.uid}),
    }, {merge: true});
    tx.set(auditRef, auditEntry(actor, {
      action: old ? "honorary.update" : "honorary.create",
      targetType: "honorary",
      targetId: ref.id,
      targetName: fields.name,
      before: old ? {name: old.name || "", title: old.title || "", published: old.published !== false} : null,
      after: {name: fields.name, title: fields.title, published: fields.published},
    }));
    return {auditId: auditRef.id, id: ref.id};
  });
}

async function honoraryDelete(db, actor, data) {
  if (!can(actor, "honorary.manage")) deny();
  const id = docId(data.id, "a recipient");
  return db.runTransaction(async (tx) => {
    const ref = db.collection("honoraryRecipients").doc(id);
    const snap = await tx.get(ref);
    if (!snap.exists) refuse("This recipient no longer exists.");
    const old = snap.data();
    const auditRef = db.collection("adminAudit").doc();
    tx.delete(ref);
    tx.set(auditRef, auditEntry(actor, {
      action: "honorary.delete",
      targetType: "honorary",
      targetId: id,
      targetName: text(old.name, 120),
      before: {name: old.name || "", title: old.title || ""},
    }));
    return {auditId: auditRef.id};
  });
}

async function honoraryReorder(db, actor, data) {
  if (!can(actor, "honorary.manage")) deny();
  const ids = lines(data.ids, 200, 200).filter((id) => !id.includes("/"));
  if (ids.length === 0) invalid("Nothing to reorder.");
  const batch = db.batch();
  ids.forEach((id, order) => batch.update(db.collection("honoraryRecipients").doc(id), {order, updatedAt: serverNow()}));
  const auditRef = db.collection("adminAudit").doc();
  batch.set(auditRef, auditEntry(actor, {
    action: "honorary.reorder",
    targetType: "honorary",
    targetId: "order",
    details: `${ids.length} recipients reordered`,
    after: ids,
  }));
  await batch.commit();
  return {auditId: auditRef.id};
}

// Copies the list built into the app into Firestore once,
// so it can be edited (only while the collection is empty).
async function honoraryImport(db, actor, data) {
  if (!can(actor, "honorary.manage")) deny();
  const items = Array.isArray(data.items) ? data.items.slice(0, 100) : [];
  if (items.length === 0) invalid("Nothing to copy.");
  const existing = await db.collection("honoraryRecipients").limit(1).get();
  if (!existing.empty) refuse("The list is already managed here.");
  const batch = db.batch();
  items.forEach((item, order) => {
    const fields = honoraryFields(item || {});
    if (!fields.name) return;
    batch.set(db.collection("honoraryRecipients").doc(), {
      ...fields,
      order,
      createdAt: serverNow(),
      createdBy: actor.uid,
      updatedAt: serverNow(),
      updatedBy: actor.uid,
    });
  });
  batch.set(db.collection("platformConfig").doc("honorary"), {managed: true}, {merge: true});
  const auditRef = db.collection("adminAudit").doc();
  batch.set(auditRef, auditEntry(actor, {
    action: "honorary.import",
    targetType: "honorary",
    targetId: "built-in",
    details: `${items.length} recipients copied from the app`,
  }));
  await batch.commit();
  return {auditId: auditRef.id};
}

// ---------------------------------------------------
// REPORT MODERATION
// ---------------------------------------------------

const MODERATION = {
  review: {permission: "moderation.review", status: "reviewing"},
  note: {permission: "moderation.review", status: null},
  reopen: {permission: "moderation.review", status: "pending"},
  dismiss: {permission: "moderation.dismiss", status: "dismissed"},
  remove: {permission: "moderation.remove", status: "removed"},
  warn: {permission: "moderation.warn", status: "warned"},
  escalate: {permission: "moderation.escalate", status: "escalated"},
};

// What a report is about: {type, collection, id, ownerUid}.
function reportTarget(report) {
  const type = text(report.type, 20) || (report.postId ? "post" : "");
  if (type === "story" && report.storyId) {
    return {type, collection: "stories", id: text(report.storyId, 200), ownerUid: text(report.reportedStoryOwnerId, 128)};
  }
  if (type === "user") {
    return {type, collection: null, id: text(report.reportedUserId, 128), ownerUid: text(report.reportedUserId, 128)};
  }
  if (report.postId) {
    return {type: "post", collection: "posts", id: text(report.postId, 200), ownerUid: text(report.reportedPostOwnerId, 128)};
  }
  return {type: type || "unknown", collection: null, id: "", ownerUid: ""};
}

async function moderateReport(db, actor, data) {
  const reportId = docId(data.reportId, "a report");
  const action = text(data.action, 20);
  const rule = MODERATION[action];
  if (!rule) invalid("Unknown moderation action.");
  if (!can(actor, rule.permission)) deny();
  const note = text(data.note, 1000);
  if (["warn", "escalate", "note"].includes(action) && note.length < 3) invalid("Write a short note first.");

  const result = await db.runTransaction(async (tx) => {
    const reportRef = db.collection("reports").doc(reportId);
    const reportSnap = await tx.get(reportRef);
    if (!reportSnap.exists) refuse("This report no longer exists.");
    const report = reportSnap.data();
    const target = reportTarget(report);
    let content = null;
    let contentRef = null;
    if (target.collection && target.id) {
      contentRef = db.collection(target.collection).doc(target.id);
      const contentSnap = await tx.get(contentRef);
      content = contentSnap.exists ? contentSnap.data() : null;
    }
    const ownerUid = text(content ? content.uid : target.ownerUid, 128) || target.ownerUid;
    if (["remove", "warn"].includes(action)) {
      if (!ownerUid) refuse("The owner of this content could not be found.");
      if (ownerUid === actor.uid) deny();
      if (ownerUid === SUPER_ADMIN_UID && !actor.superAdmin) deny();
    }
    if (action === "remove") {
      if (!contentRef) refuse("Accounts are handled with Restrict, Suspend or Ban.");
      if (!content) refuse("This content was already removed or deleted.");
      if (!actor.superAdmin) {
        const official = await tx.get(db.collection("adminAppointments").doc(ownerUid));
        if (official.exists && official.data().status === "active") deny();
      }
    }

    const before = text(report.status, 20) || "pending";
    const after = rule.status || before;
    const auditRef = db.collection("adminAudit").doc();
    const label = content ? postLabel(content) : (target.type === "user" ? "Account" : target.type);

    if (action === "remove") {
      const archiveId = `${target.type}_${target.id}`;
      tx.set(db.collection("adminRemovedContent").doc(archiveId), {
        type: target.type,
        collection: target.collection,
        contentId: target.id,
        ownerUid,
        data: content,
        reportId,
        reason: note,
        removedBy: actor.uid,
        removedByName: actor.name,
        removedAt: serverNow(),
        restored: false,
      });
      tx.delete(contentRef);
      if (target.collection === "posts") tx.delete(db.collection("globalPins").doc(target.id));
    }
    if (action === "warn") {
      tx.set(db.collection("userWarnings").doc(), {
        uid: ownerUid,
        reportId,
        contentType: target.type,
        contentId: target.id,
        note,
        by: actor.uid,
        createdAt: serverNow(),
      });
    }
    if (action === "escalate") {
      tx.set(db.collection("adminEscalations").doc(), {
        fromUid: actor.uid,
        fromName: actor.name,
        fromRole: actor.roleTitle,
        category: "report",
        targetType: "report",
        targetId: reportId,
        summary: note,
        status: "open",
        createdAt: serverNow(),
      });
    }
    tx.set(reportRef.collection("history").doc(), {
      action,
      note,
      actorUid: actor.uid,
      actorName: actor.name,
      actorRole: actor.roleTitle,
      at: serverNow(),
    });
    tx.update(reportRef, {
      status: after,
      ...(note ? {moderatorNote: note} : {}),
      lastAction: action,
      reviewedBy: actor.uid,
      reviewedAt: serverNow(),
    });
    tx.set(auditRef, auditEntry(actor, {
      action: `moderation.${action}`,
      targetType: "report",
      targetId: reportId,
      targetName: label,
      details: note,
      before,
      after,
    }));
    return {
      auditId: auditRef.id,
      ownerUid,
      type: target.type,
      reporterUid: text(report.reportedBy || report.reporterId || report.reporterUid || report.uid, 128),
    };
  });

  if (action === "warn") {
    await notify(db, result.ownerUid, "adminWarning",
      `A Nubify moderator sent you a warning about your ${result.type === "story" ? "story" : "post"}: ${note}`);
  }
  const reporter = result.reporterUid;
  if (reporter && reporter !== result.ownerUid && ["remove", "warn", "dismiss"].includes(action)) {
    await notify(db, reporter, action === "dismiss" ? "reportDismissed" : "reportActioned",
      action === "dismiss" ?
        "Thank you for your report. A Nubify moderator reviewed it and found it does not break the community rules." :
        "Thank you for your report. A Nubify moderator reviewed it and took action.");
  }
  if (action === "remove") {
    await notify(db, result.ownerUid, "adminRemoval",
      `Your ${result.type === "story" ? "story" : "post"} was removed by a Nubify moderator for breaking the community rules.${note ? ` Reason: ${note}` : ""}`);
  }
  return {auditId: result.auditId};
}

async function restoreContent(db, actor, data) {
  if (!can(actor, "moderation.remove")) deny();
  const removedId = docId(data.removedId, "removed content");
  return db.runTransaction(async (tx) => {
    const archiveRef = db.collection("adminRemovedContent").doc(removedId);
    const archive = await tx.get(archiveRef);
    if (!archive.exists) refuse("This record no longer exists.");
    const record = archive.data();
    if (record.restored === true) refuse("This content was already restored.");
    if (!record.collection || !record.contentId || !record.data) refuse("This content cannot be restored.");
    const contentRef = db.collection(record.collection).doc(record.contentId);
    const current = await tx.get(contentRef);
    if (current.exists) refuse("Something with the same id exists again.");
    const auditRef = db.collection("adminAudit").doc();
    tx.set(contentRef, record.data);
    tx.update(archiveRef, {restored: true, restoredBy: actor.uid, restoredAt: serverNow()});
    tx.set(auditRef, auditEntry(actor, {
      action: "moderation.restore",
      targetType: record.type || "content",
      targetId: record.contentId,
      targetName: postLabel(record.data || {}),
      before: "removed",
      after: "restored",
    }));
    return {auditId: auditRef.id};
  });
}

// ---------------------------------------------------
// MARKETPLACE: remove / restore a listing
// ---------------------------------------------------

async function marketModerateListing(db, actor, data) {
  const listingId = docId(data.listingId, "a listing");
  const action = text(data.action, 20);
  if (!["remove", "restore"].includes(action)) invalid("Unknown Marketplace action.");
  if (!can(actor, action === "remove" ? "market.remove" : "market.restore")) deny();
  const note = text(data.note, 1000);
  if (action === "remove" && note.length < 3) invalid("Write the reason first.");

  const result = await db.runTransaction(async (tx) => {
    const ref = db.collection("marketplaceProducts").doc(listingId);
    const snap = await tx.get(ref);
    if (!snap.exists) refuse("This listing no longer exists.");
    const listing = snap.data();
    if (listing.sellerId === actor.uid) deny();
    const now = Timestamp.now();
    const auditRef = db.collection("adminAudit").doc();
    if (action === "remove") {
      if (listing.adminRemoved === true) refuse("This listing is already removed.");
      const visible = listing.status === "available";
      tx.update(ref, {
        adminRemoved: true,
        adminRemovedPreviousStatus: listing.status || "",
        adminRemovedReason: note,
        adminRemovedBy: actor.uid,
        adminRemovedAt: now,
        ...(visible ? {status: "unavailable", publicVisible: false, soldAt: null, unavailableAt: now, archivedAt: null} : {publicVisible: false}),
        updatedAt: now,
      });
    } else {
      if (listing.adminRemoved !== true) refuse("This listing is not removed.");
      const back = listing.adminRemovedPreviousStatus === "available" && listing.status === "unavailable";
      tx.update(ref, {
        adminRemoved: false,
        adminRemovedPreviousStatus: FieldValue.delete(),
        adminRemovedReason: FieldValue.delete(),
        adminRemovedBy: FieldValue.delete(),
        adminRemovedAt: FieldValue.delete(),
        ...(back ? {status: "available", publicVisible: true, unavailableAt: null} : {}),
        updatedAt: now,
      });
    }
    tx.set(auditRef, auditEntry(actor, {
      action: `market.listing.${action}`,
      targetType: "listing",
      targetId: listingId,
      targetName: text(listing.title, 120),
      details: note,
      before: action === "remove" ? listing.status || "" : "removed",
      after: action === "remove" ? "removed" : "restored",
    }));
    return {auditId: auditRef.id, sellerId: text(listing.sellerId, 128), title: text(listing.title, 120)};
  });

  await notify(db, result.sellerId, action === "remove" ? "marketplaceListingRemoved" : "marketplaceListingRestored",
    action === "remove" ?
      `Your Marketplace listing "${result.title}" was removed by Nubify. Reason: ${note}` :
      `Your Marketplace listing "${result.title}" was restored by Nubify.`,
    {marketplacePath: "/marketplace/listing", marketplaceListingId: listingId});
  return {auditId: result.auditId};
}

// ---------------------------------------------------
// VERIFICATION REQUESTS (verificationRequests/{uid})
// ---------------------------------------------------

const VERIFY = {
  approve: {permission: "verification.approve", status: "approved"},
  reject: {permission: "verification.reject", status: "rejected"},
  request_info: {permission: "verification.request_info", status: "needs_info"},
  note: {permission: "verification.review", status: null},
  escalate: {permission: "verification.review", status: null},
};

async function verificationDecide(db, actor, data) {
  const uid = docId(data.uid, "a request");
  const decision = text(data.decision, 20);
  const rule = VERIFY[decision];
  if (!rule) invalid("Unknown decision.");
  if (!can(actor, rule.permission)) deny();
  if (uid === actor.uid || uid === SUPER_ADMIN_UID) deny();
  const note = text(data.note, 1000);
  if (["reject", "request_info", "note", "escalate"].includes(decision) && note.length < 3) invalid("Write a short note first.");

  const result = await db.runTransaction(async (tx) => {
    const requestRef = db.collection("verificationRequests").doc(uid);
    const userRef = db.collection("users").doc(uid);
    const [requestSnap, userSnap, officialSnap] = await tx.getAll(requestRef, userRef, db.collection("adminAppointments").doc(uid));
    if (!requestSnap.exists) refuse("This request no longer exists.");
    if (!userSnap.exists) refuse("This account no longer exists.");
    const request = requestSnap.data();
    const user = userSnap.data();
    const before = text(request.status, 20) || "pending";
    if (["approve", "reject", "request_info"].includes(decision) && !["pending", "needs_info"].includes(before)) {
      refuse("This request was already decided.");
    }
    const auditRef = db.collection("adminAudit").doc();
    if (decision === "approve") {
      const badge = text(user.verifiedBadge, 10);
      if (badge === "green" || badge === "gold" || (officialSnap.exists && officialSnap.data().status === "active")) {
        refuse("Officials keep the badge of their appointment.");
      }
      tx.update(userRef, {verifiedBadge: "blue", adminActionId: auditRef.id});
    }
    if (decision === "escalate") {
      tx.set(db.collection("adminEscalations").doc(), {
        fromUid: actor.uid,
        fromName: actor.name,
        fromRole: actor.roleTitle,
        category: "verification",
        targetType: "user",
        targetId: uid,
        summary: note,
        status: "open",
        createdAt: serverNow(),
      });
    }
    tx.set(requestRef.collection("history").doc(), {
      decision,
      note,
      actorUid: actor.uid,
      actorName: actor.name,
      at: serverNow(),
    });
    if (rule.status) {
      tx.update(requestRef, {
        status: rule.status,
        decidedBy: actor.uid,
        decidedAt: serverNow(),
        // Shown to the student for "rejected" / "needs info".
        publicReason: decision === "approve" ? "" : note,
        updatedAt: serverNow(),
      });
    }
    tx.set(auditRef, auditEntry(actor, {
      action: `verification.${decision}`,
      targetType: "user",
      targetId: uid,
      targetName: personName(user),
      details: note,
      before,
      after: rule.status || before,
    }));
    return {auditId: auditRef.id};
  });

  const messages = {
    approve: "Your verification request was approved. You now have the Blue badge.",
    reject: `Your verification request was not approved. Reason: ${note}`,
    request_info: `Nubify needs more information for your verification request: ${note}`,
  };
  if (messages[decision]) await notify(db, uid, "verificationUpdate", messages[decision]);
  return result;
}

// ---------------------------------------------------
// ANNOUNCEMENTS (announcements/{id})
// ---------------------------------------------------

function announcementFields(input) {
  const audience = input.audience === "faculties" ? "faculties" : "all";
  const faculties = audience === "faculties" ? lines(input.faculties, 30, 160) : [];
  const ms = (v) => (Number.isFinite(Number(v)) && Number(v) > 0 ? Timestamp.fromMillis(Number(v)) : null);
  return {
    title: text(input.title, 140),
    body: text(input.body, 4000),
    imageUrl: text(input.imageUrl, 2000),
    audience,
    faculties,
    publishAt: ms(input.publishAt),
    expiresAt: ms(input.expiresAt),
    notify: input.notify === true,
  };
}

async function announcementSave(db, actor, data) {
  const id = data.id ? docId(data.id, "an announcement") : null;
  if (!can(actor, id ? "comms.edit" : "comms.create")) deny();
  const fields = announcementFields(data.announcement && typeof data.announcement === "object" ? data.announcement : {});
  if (!fields.title || !fields.body) invalid("Give the announcement a title and a message.");
  if (fields.audience === "faculties" && fields.faculties.length === 0) invalid("Choose at least one faculty.");
  if (fields.notify && !can(actor, "comms.notify")) deny();
  return db.runTransaction(async (tx) => {
    const ref = id ? db.collection("announcements").doc(id) : db.collection("announcements").doc();
    const snap = await tx.get(ref);
    if (id && !snap.exists) refuse("This announcement no longer exists.");
    const old = snap.exists ? snap.data() : null;
    if (old && old.status === "published" && old.delivered === true && fields.notify && old.notify !== true) {
      refuse("This announcement was already sent.");
    }
    const auditRef = db.collection("adminAudit").doc();
    tx.set(ref, {
      ...fields,
      status: old ? old.status : "draft",
      updatedAt: serverNow(),
      updatedBy: actor.uid,
      ...(old ? {} : {createdAt: serverNow(), createdBy: actor.uid, createdByName: actor.name, delivered: false, stats: {targeted: 0, delivered: 0}}),
    }, {merge: true});
    tx.set(auditRef, auditEntry(actor, {
      action: old ? "comms.announcement.update" : "comms.announcement.create",
      targetType: "announcement",
      targetId: ref.id,
      targetName: fields.title,
      before: old ? {title: old.title || "", status: old.status || ""} : null,
      after: {title: fields.title, audience: fields.audience, faculties: fields.faculties},
    }));
    return {auditId: auditRef.id, id: ref.id};
  });
}

// Sends one notification per person in the audience (in
// batches), once, and records how many were sent.
async function deliverAnnouncement(db, id) {
  const ref = db.collection("announcements").doc(id);
  const snap = await ref.get();
  if (!snap.exists) return 0;
  const a = snap.data();
  if (a.delivered === true || a.notify !== true) return 0;
  await ref.update({delivered: true});
  const queries = a.audience === "faculties" && Array.isArray(a.faculties) && a.faculties.length ?
    [db.collection("users").where("faculty", "in", a.faculties.slice(0, 30))] :
    [db.collection("users")];
  let sent = 0;
  for (const query of queries) {
    let last = null;
    for (;;) {
      let page = query.orderBy("__name__").limit(400);
      if (last) page = page.startAfter(last);
      const users = await page.select("accountStatus").get();
      if (users.empty) break;
      const batch = db.batch();
      for (const user of users.docs) {
        if ((user.get("accountStatus") || "active") === "banned") continue;
        const n = db.collection("notifications").doc();
        batch.set(n, {
          notificationId: n.id,
          receiverId: user.id,
          senderId: "system",
          type: "announcement",
          message: text(a.title, 140),
          announcementId: id,
          postId: null,
          repostPostId: null,
          commentId: null,
          replyId: null,
          storyId: null,
          isRead: false,
          createdAt: Timestamp.now(),
        });
        sent++;
      }
      await batch.commit();
      last = users.docs[users.docs.length - 1];
      if (users.size < 400) break;
    }
  }
  await ref.update({"stats.targeted": sent, "stats.delivered": sent, "deliveredAt": serverNow()});
  return sent;
}

async function announcementPublish(db, actor, data) {
  const id = docId(data.id, "an announcement");
  const when = data.when === "schedule" ? "schedule" : "now";
  if (!can(actor, when === "now" ? "comms.publish" : "comms.schedule")) deny();
  const result = await db.runTransaction(async (tx) => {
    const ref = db.collection("announcements").doc(id);
    const snap = await tx.get(ref);
    if (!snap.exists) refuse("This announcement no longer exists.");
    const a = snap.data();
    if (a.notify === true && !can(actor, "comms.notify")) deny();
    if (when === "schedule" && !(a.publishAt && millisOf(a.publishAt) > Date.now())) {
      refuse("Set a publish date in the future first.");
    }
    const status = when === "now" ? "published" : "scheduled";
    const auditRef = db.collection("adminAudit").doc();
    tx.update(ref, {
      status,
      ...(when === "now" ? {publishedAt: serverNow(), publishedBy: actor.uid} : {scheduledBy: actor.uid}),
      updatedAt: serverNow(),
    });
    tx.set(auditRef, auditEntry(actor, {
      action: when === "now" ? "comms.announcement.publish" : "comms.announcement.schedule",
      targetType: "announcement",
      targetId: id,
      targetName: text(a.title, 140),
      before: a.status || "draft",
      after: status,
    }));
    return {auditId: auditRef.id, status};
  });
  if (result.status === "published") result.sent = await deliverAnnouncement(db, id);
  return result;
}

async function announcementEnd(db, actor, data) {
  const id = docId(data.id, "an announcement");
  const remove = data.remove === true;
  if (!can(actor, remove ? "comms.edit" : "comms.publish")) deny();
  return db.runTransaction(async (tx) => {
    const ref = db.collection("announcements").doc(id);
    const snap = await tx.get(ref);
    if (!snap.exists) refuse("This announcement no longer exists.");
    const a = snap.data();
    if (remove && a.status === "published") refuse("End the announcement before deleting it.");
    const auditRef = db.collection("adminAudit").doc();
    if (remove) tx.delete(ref);
    else tx.update(ref, {status: "ended", endedAt: serverNow(), updatedAt: serverNow()});
    tx.set(auditRef, auditEntry(actor, {
      action: remove ? "comms.announcement.delete" : "comms.announcement.end",
      targetType: "announcement",
      targetId: id,
      targetName: text(a.title, 140),
      before: a.status || "",
      after: remove ? "deleted" : "ended",
    }));
    return {auditId: auditRef.id};
  });
}

// Publishes scheduled announcements when due and ends
// expired ones.
exports.nubifyAnnouncementSweep = onSchedule(
  {schedule: "every 10 minutes", timeZone: "Africa/Cairo", region: REGION},
  async () => {
    const db = getFirestore();
    const now = Timestamp.now();
    const due = await db.collection("announcements").where("status", "==", "scheduled").where("publishAt", "<=", now).get();
    for (const doc of due.docs) {
      await doc.ref.update({status: "published", publishedAt: serverNow(), publishedBy: doc.get("scheduledBy") || "schedule"});
      await deliverAnnouncement(db, doc.id);
    }
    const expired = await db.collection("announcements").where("status", "==", "published").where("expiresAt", "<=", now).get();
    for (const doc of expired.docs) await doc.ref.update({status: "ended", endedAt: serverNow()});
    logger.info("Announcement sweep", {published: due.size, ended: expired.size});
  },
);

// ---------------------------------------------------
// OFFICIAL NUBIFY ACCOUNT (platformConfig/official)
// ---------------------------------------------------

async function officialUid(db) {
  const snap = await db.collection("platformConfig").doc("official").get();
  return text(snap.exists ? snap.data().uid : "", 128) || SUPER_ADMIN_UID;
}

async function officialSetAccount(db, actor, data) {
  if (!actor.superAdmin) deny();
  const uid = docId(data.uid, "an account");
  const user = await db.collection("users").doc(uid).get();
  if (!user.exists) refuse("This account does not exist.");
  const before = await officialUid(db);
  const auditRef = db.collection("adminAudit").doc();
  const batch = db.batch();
  batch.set(db.collection("platformConfig").doc("official"), {uid, updatedAt: serverNow(), updatedBy: actor.uid}, {merge: true});
  batch.set(auditRef, auditEntry(actor, {
    action: "config.official.update",
    targetType: "config",
    targetId: "official",
    targetName: personName(user.data()),
    before,
    after: uid,
  }));
  await batch.commit();
  return {auditId: auditRef.id};
}

async function officialUpdateProfile(db, actor, data) {
  if (!can(actor, "content.edit")) deny();
  const uid = await officialUid(db);
  if (uid === SUPER_ADMIN_UID && !actor.superAdmin) deny();
  const ref = db.collection("users").doc(uid);
  const snap = await ref.get();
  if (!snap.exists) refuse("The official account does not exist.");
  const old = snap.data();
  const update = {};
  if (data.fullName !== undefined) update.fullName = text(data.fullName, 80);
  if (data.favoriteQuote !== undefined) update.favoriteQuote = text(data.favoriteQuote, 300);
  if (data.photoUrl !== undefined && text(data.photoUrl, 2000)) update.photoUrl = text(data.photoUrl, 2000);
  if (Object.keys(update).length === 0) invalid("Nothing to change.");
  if (update.fullName !== undefined && update.fullName.length < 2) invalid("Write the name.");
  const auditRef = db.collection("adminAudit").doc();
  const batch = db.batch();
  batch.update(ref, update);
  batch.set(auditRef, auditEntry(actor, {
    action: "content.official.profile",
    targetType: "user",
    targetId: uid,
    targetName: personName(old),
    before: Object.fromEntries(Object.keys(update).map((k) => [k, old[k] === undefined ? null : old[k]])),
    after: update,
  }));
  await batch.commit();
  return {auditId: auditRef.id};
}

async function officialPost(db, actor, data) {
  if (!can(actor, "content.create") || !can(actor, "content.publish")) deny();
  const caption = text(data.caption, 5000);
  const imageUrl = text(data.imageUrl, 2000);
  if (!caption && !imageUrl) invalid("Write something or add a picture.");
  const uid = await officialUid(db);
  const userSnap = await db.collection("users").doc(uid).get();
  if (!userSnap.exists) refuse("The official account does not exist.");
  const user = userSnap.data();
  const ref = db.collection("posts").doc();
  const media = imageUrl ? [{url: imageUrl, type: "image", fileName: "official.jpg", storagePath: text(data.imagePath, 400), order: 0, thumbnailUrl: imageUrl}] : [];
  const auditRef = db.collection("adminAudit").doc();
  const batch = db.batch();
  batch.set(ref, {
    postId: ref.id,
    uid,
    username: text(user.username, 60),
    fullName: text(user.fullName, 120),
    photoUrl: text(user.photoUrl, 2000),
    caption,
    thumbnailUrl: imageUrl,
    media,
    mediaCount: media.length,
    isNUBuzz: false,
    postType: imageUrl ? "image" : "text",
    hasPoll: false,
    poll: null,
    taggedUsers: [],
    taggedUserIds: [],
    likeCount: 0,
    commentCount: 0,
    repostCount: 0,
    shareCount: 0,
    viewCount: 0,
    createdAt: Timestamp.now(),
    isRepost: false,
    isHidden: false,
    isRootHidden: false,
    officialPostBy: actor.uid,
  });
  batch.set(auditRef, auditEntry(actor, {
    action: "content.official.post",
    targetType: "post",
    targetId: ref.id,
    targetName: postLabel({fullName: user.fullName, caption}),
    after: {caption: caption.slice(0, 200), image: imageUrl ? "yes" : "no"},
  }));
  await batch.commit();
  return {auditId: auditRef.id, postId: ref.id};
}

async function officialPostRemove(db, actor, data) {
  if (!can(actor, "content.delete")) deny();
  const postId = docId(data.postId, "a post");
  const uid = await officialUid(db);
  return db.runTransaction(async (tx) => {
    const ref = db.collection("posts").doc(postId);
    const snap = await tx.get(ref);
    if (!snap.exists) refuse("This post no longer exists.");
    const post = snap.data();
    if (post.uid !== uid) deny();
    const auditRef = db.collection("adminAudit").doc();
    tx.set(db.collection("adminRemovedContent").doc(`post_${postId}`), {
      type: "post",
      collection: "posts",
      contentId: postId,
      ownerUid: uid,
      data: post,
      reportId: "",
      reason: "Official post removed",
      removedBy: actor.uid,
      removedByName: actor.name,
      removedAt: serverNow(),
      restored: false,
    });
    tx.delete(ref);
    tx.delete(db.collection("globalPins").doc(postId));
    tx.set(auditRef, auditEntry(actor, {
      action: "content.official.remove",
      targetType: "post",
      targetId: postId,
      targetName: postLabel(post),
      before: "published",
      after: "removed",
    }));
    return {auditId: auditRef.id};
  });
}

// ---------------------------------------------------
// NUBi SETTINGS (platformConfig/nubiAi). No keys here:
// the API key stays a server secret.
// ---------------------------------------------------

// Groq names look like "openai/gpt-oss-20b", so "/" is allowed.
const MODEL_NAME = /^[a-z0-9][a-z0-9./_-]{2,80}$/;
const AI_FEATURES = ["tutor", "import", "vision"];
const AI_PROVIDERS = ["groq"];
const BUDGET_POLICIES = ["warn", "limit", "essential"];

async function saveAiConfig(db, actor, data) {
  if (!can(actor, "ai.configure")) deny();
  const input = data.config && typeof data.config === "object" ? data.config : {};
  const model = text(input.model, 80);
  const fallbackModel = text(input.fallbackModel, 80);
  const visionModel = text(input.visionModel, 80);
  if (!MODEL_NAME.test(model)) invalid("Write a valid model name.");
  if (fallbackModel && !MODEL_NAME.test(fallbackModel)) invalid("Write a valid fallback model name.");
  if (visionModel && !MODEL_NAME.test(visionModel)) invalid("Write a valid picture model name.");
  const number = (v, min, max, fallback) => {
    const n = Math.round(Number(v));
    return Number.isFinite(n) ? Math.max(min, Math.min(max, n)) : fallback;
  };
  const money = (v, max, fallback) => {
    const n = Number(v);
    return Number.isFinite(n) ? Math.max(0, Math.min(max, Math.round(n * 1e6) / 1e6)) : fallback;
  };
  const pick = (v, allowed) => allowed.includes(v) ? v : allowed[0];
  const features = {};
  for (const f of AI_FEATURES) features[f] = !(input.features && input.features[f] === false);
  // Prices per 1 million tokens, typed by the admin from the
  // provider's price page (never guessed by the server).
  const prices = (Array.isArray(input.prices) ? input.prices : [])
    .slice(0, 10)
    .map((p) => ({
      model: text(p && p.model, 80),
      input: money(p && p.input, 1000, null),
      output: money(p && p.output, 1000, null),
    }))
    .filter((p) => MODEL_NAME.test(p.model) && p.input !== null && p.output !== null);
  const config = {
    provider: pick(input.provider, AI_PROVIDERS),
    model,
    fallbackModel,
    // Empty means picture reading is off.
    visionModel,
    fallbackOnLowSupport: input.fallbackOnLowSupport !== false,
    perStudentDailyLimit: number(input.perStudentDailyLimit, 0, 1000, 30),
    // New lecture files and photos one student may add per day.
    dailyFileUploads: number(input.dailyFileUploads, 1, 100, 3),
    dailyPhotoUploads: number(input.dailyPhotoUploads, 1, 100, 3),
    globalDailyLimit: number(input.globalDailyLimit, 0, 1000000, 2000),
    maxOutputTokens: number(input.maxOutputTokens, 100, 8192, 2500),
    monthlyBudgetUsd: money(input.monthlyBudgetUsd, 100000, 0),
    budgetPolicy: pick(input.budgetPolicy, BUDGET_POLICIES),
    budgetDailyLimit: number(input.budgetDailyLimit, 0, 1000, 5),
    prices,
    features,
  };
  const ref = db.collection("platformConfig").doc("nubiAi");
  const old = await ref.get();
  const auditRef = db.collection("adminAudit").doc();
  const batch = db.batch();
  batch.set(ref, {...config, updatedAt: serverNow(), updatedBy: actor.uid});
  batch.set(auditRef, auditEntry(actor, {
    action: "config.ai.update",
    targetType: "config",
    targetId: "nubiAi",
    targetName: "NUBi settings",
    before: old.exists ? Object.fromEntries(Object.keys(config).map((k) => [k, old.data()[k] === undefined ? null : old.data()[k]])) : null,
    after: config,
  }));
  await batch.commit();
  return {auditId: auditRef.id};
}

// ---------------------------------------------------
// LIVE SPACES LIMITS (platformConfig/liveSpaces): rooms live
// at once (2-100), rooms per person per day, speakers,
// listeners, room length and the "server busy" margins.
// The Live Spaces functions read it within a minute.
// ---------------------------------------------------

async function saveLiveSpacesConfig(db, actor, data) {
  if (!can(actor, "spaces.configure")) deny();
  const config = liveSpacesRules.configUpdate(data.config);
  const ref = db.collection("platformConfig").doc("liveSpaces");
  const old = await ref.get();
  const auditRef = db.collection("adminAudit").doc();
  const batch = db.batch();
  batch.set(ref, {...config, updatedAt: serverNow(), updatedBy: actor.uid});
  batch.set(auditRef, auditEntry(actor, {
    action: "config.liveSpaces.update",
    targetType: "config",
    targetId: "liveSpaces",
    targetName: "Live Spaces limits",
    before: old.exists ? Object.fromEntries(Object.keys(config).map((k) => [k, old.data()[k] === undefined ? null : old.data()[k]])) : null,
    after: config,
  }));
  await batch.commit();
  return {auditId: auditRef.id, config};
}

// ---------------------------------------------------
// EXPLORE NUB (nubify_explore_places): campus photos with
// their place name. Only the Super Admin and administrators
// granted the Explore NUB permissions (separate from NUB Map)
// add (explore.add), rename (explore.edit) or remove
// (explore.delete); students only view.
// ---------------------------------------------------

function placeName(value) {
  const name = text(value, 60);
  if (name.length < 2) invalid("Write the place name.");
  return name;
}

async function exploreAdd(db, actor, data) {
  if (!can(actor, "explore.add")) deny();
  const name = placeName(data.name);
  const contentType = text(data.contentType, 40);
  const ext = IMAGE_TYPES[contentType];
  if (!ext) invalid("Choose a JPG, PNG or WEBP picture.");
  const buffer = Buffer.from(String(data.base64 || ""), "base64");
  if (buffer.length < 100) invalid("The picture is empty.");
  if (buffer.length > 4 * 1024 * 1024) invalid("The picture must be smaller than 4 MB.");
  const path = `adminMedia/explore/${Date.now()}_${crypto.randomBytes(6).toString("hex")}.${ext}`;
  const file = getStorage().bucket().file(path);
  await file.save(buffer, {contentType, resumable: false, metadata: {cacheControl: "public,max-age=31536000"}});
  const photoUrl = await getDownloadURL(file);
  const ref = db.collection("nubify_explore_places").doc();
  const auditRef = db.collection("adminAudit").doc();
  const batch = db.batch();
  batch.set(ref, {name, photoUrl, storagePath: path, createdAt: serverNow(), createdBy: actor.uid});
  batch.set(auditRef, auditEntry(actor, {
    action: "explore.add",
    targetType: "explore",
    targetId: ref.id,
    targetName: name,
    after: {name},
  }));
  await batch.commit();
  return {auditId: auditRef.id, id: ref.id};
}

async function exploreRename(db, actor, data) {
  if (!can(actor, "explore.edit")) deny();
  const id = docId(data.id, "a photo");
  const name = placeName(data.name);
  return db.runTransaction(async (tx) => {
    const ref = db.collection("nubify_explore_places").doc(id);
    const snap = await tx.get(ref);
    if (!snap.exists) refuse("This photo no longer exists.");
    const before = text(snap.data().name, 60);
    const auditRef = db.collection("adminAudit").doc();
    tx.update(ref, {name, updatedAt: serverNow(), updatedBy: actor.uid});
    tx.set(auditRef, auditEntry(actor, {
      action: "explore.rename",
      targetType: "explore",
      targetId: id,
      targetName: name,
      before: {name: before},
      after: {name},
    }));
    return {auditId: auditRef.id};
  });
}

async function exploreRemove(db, actor, data) {
  if (!can(actor, "explore.delete")) deny();
  const id = docId(data.id, "a photo");
  const ref = db.collection("nubify_explore_places").doc(id);
  const snap = await ref.get();
  if (!snap.exists) refuse("This photo no longer exists.");
  const place = snap.data();
  const auditRef = db.collection("adminAudit").doc();
  const batch = db.batch();
  batch.delete(ref);
  batch.set(auditRef, auditEntry(actor, {
    action: "explore.remove",
    targetType: "explore",
    targetId: id,
    targetName: text(place.name, 60),
    before: {name: text(place.name, 60)},
  }));
  await batch.commit();
  const path = text(place.storagePath, 400);
  if (path) {
    try {
      await getStorage().bucket().file(path).delete({ignoreNotFound: true});
    } catch (error) {
      logger.warn("Explore photo file not removed", {path, error: String(error)});
    }
  }
  return {auditId: auditRef.id};
}

// ---------------------------------------------------
// MESSAGING NUMBERS (counts only; messages stay private:
// the rules let no administrator read them, so only the
// server counts them and only totals are returned)
// ---------------------------------------------------

async function messagingStats(db, actor) {
  if (!can(actor, "dashboard.analytics_detailed") && !can(actor, "dashboard.analytics")) deny();
  const count = async (query) => (await query.count().get()).data().count;
  const w = cairoWall(Date.now());
  const today = cairoDayStart(w.year, w.month, w.day);
  const messages = db.collectionGroup("messages");
  const [conversations, groups, all, todayCount] = await Promise.all([
    count(db.collection("conversations")),
    count(db.collection("chatGroups")),
    count(messages),
    count(messages.where("createdAt", ">=", Timestamp.fromMillis(today))),
  ]);
  const days = await Promise.all([6, 5, 4, 3, 2, 1, 0].map(async (i) => {
    const start = cairoDayStart(w.year, w.month, w.day - i);
    const end = cairoDayStart(w.year, w.month, w.day - i + 1);
    const n = await count(messages.where("createdAt", ">=", Timestamp.fromMillis(start)).where("createdAt", "<", Timestamp.fromMillis(end)));
    return {day: cairoDayKey(start), count: n};
  }));
  return {conversations, groups, messages: all, messagesToday: todayCount, days};
}

// ---------------------------------------------------
// ACTIVE USERS RANKED BY ENGAGEMENT
//
// For one period (today, 7, 30 or 365 days, or all time):
// everyone who used Nubify in it, ranked by what they did
// in it. Each count is weighted and added up; the highest
// total is number 1. Time spent and active days come from
// userActivity (time is recorded by the app from
// 10 December 2026). Results are kept for 5 minutes.
// ---------------------------------------------------

const RANK_PERIODS = {day: 0, week: 7, month: 30, year: 365, all: -1};
const RANK_WEIGHTS = {
  posts: 5,
  stories: 3,
  comments: 3,
  replies: 2,
  likes: 1,
  games: 2,
  nubi: 2,
  arabic: 1,
  listings: 3,
  days: 4,
  minutes: 0.2,
};
const RANK_LIMIT = 300;
const RANK_CACHE_MS = 5 * 60000;

function rankScore(counts) {
  let total = 0;
  for (const [key, weight] of Object.entries(RANK_WEIGHTS)) {
    total += (Number(counts[key]) || 0) * weight;
  }
  return Math.round(total * 10) / 10;
}

async function engagementFor(db, uid, start, startDay, missing) {
  const safe = async (name, work) => {
    try {
      return await work();
    } catch (error) {
      // Usually an index still being built: say so instead
      // of failing the whole list.
      missing.add(name);
      logger.warn("Ranking count failed", {name, error: String(error)});
      return 0;
    }
  };
  const count = (name, query) => safe(name, async () => (await query.count().get()).data().count);
  const since = (query, field) => query.where(field, ">=", start);
  const [posts, stories, comments, replies, likes, games, nubi, arabic, listings, activity] = await Promise.all([
    count("posts", since(db.collection("posts").where("uid", "==", uid), "createdAt")),
    count("stories", since(db.collection("stories").where("uid", "==", uid), "createdAt")),
    count("comments", since(db.collectionGroup("comments").where("uid", "==", uid), "createdAt")),
    count("replies", since(db.collectionGroup("replies").where("uid", "==", uid), "createdAt")),
    count("likes", since(db.collectionGroup("likes").where("uid", "==", uid), "createdAt")),
    count("games", since(db.collection("gameTables").where("memberIds", "array-contains", uid), "finishedAt")),
    count("nubi", since(db.collection("nubiUsage").where("uid", "==", uid), "createdAt")),
    count("arabic", since(db.collection("egyptianArabicProgress").doc(uid).collection("reviews"), "reviewedAt")),
    count("listings", since(db.collection("marketplaceProducts").where("sellerId", "==", uid), "createdAt")),
    safe("activity", async () => {
      const snap = await db.collection("userActivity")
        .where("uid", "==", uid)
        .where("day", ">=", startDay)
        .aggregate({days: AggregateField.count(), seconds: AggregateField.sum("seconds")})
        .get();
      return snap.data();
    }),
  ]);
  const days = activity && typeof activity === "object" ? Number(activity.days) || 0 : 0;
  const seconds = activity && typeof activity === "object" ? Number(activity.seconds) || 0 : 0;
  return {
    posts, stories, comments, replies, likes, games, nubi, arabic, listings,
    days,
    minutes: Math.round(seconds / 60),
  };
}

async function activeRanking(db, actor, data) {
  if (!can(actor, "dashboard.analytics") && !can(actor, "dashboard.overview")) deny();
  const period = text(data.period, 10);
  if (!Object.prototype.hasOwnProperty.call(RANK_PERIODS, period)) invalid("Unknown period.");
  const cacheRef = db.collection("adminRankings").doc(period);
  if (data.refresh !== true) {
    const cached = await cacheRef.get();
    const at = cached.get("computedAt");
    if (cached.exists && at && Date.now() - at.toMillis() < RANK_CACHE_MS) {
      return {...cached.data(), computedAt: at.toMillis(), cached: true};
    }
  }

  const now = Date.now();
  const w = cairoWall(now);
  const days = RANK_PERIODS[period];
  const startMs = days < 0 ? 1 : days === 0 ? cairoDayStart(w.year, w.month, w.day) : now - days * DAY;
  const start = Timestamp.fromMillis(startMs);
  const startDay = days < 0 ? "0000-00-00" : cairoDayKey(startMs);

  // Who used Nubify in the period (the same people the
  // dashboard cards count).
  let uids;
  if (period === "day") {
    const snap = await db.collection("userActivity").where("day", "==", cairoDayKey(now)).get();
    uids = [...new Set(snap.docs.map((d) => text(d.get("uid"), 128)).filter((u) => u))];
  } else {
    const snap = await db.collection("users")
      .where("lastActiveAt", ">=", start)
      .orderBy("lastActiveAt", "desc")
      .limit(RANK_LIMIT)
      .select()
      .get();
    uids = snap.docs.map((d) => d.id);
  }
  uids = uids.slice(0, RANK_LIMIT);

  const profiles = new Map();
  for (let i = 0; i < uids.length; i += 100) {
    const refs = uids.slice(i, i + 100).map((u) => db.collection("users").doc(u));
    if (refs.length === 0) continue;
    const docs = await db.getAll(...refs);
    for (const doc of docs) profiles.set(doc.id, doc.exists ? doc.data() : {});
  }

  const missing = new Set();
  const rows = [];
  // Ten people at a time keeps the database calm.
  for (let i = 0; i < uids.length; i += 10) {
    const part = await Promise.all(uids.slice(i, i + 10).map(async (uid) => {
      const counts = await engagementFor(db, uid, start, startDay, missing);
      const user = profiles.get(uid) || {};
      const last = user.lastActiveAt && typeof user.lastActiveAt.toMillis === "function" ? user.lastActiveAt.toMillis() : 0;
      return {
        uid,
        fullName: text(user.fullName, 120),
        username: text(user.username, 60),
        photoUrl: text(user.photoUrl, 1000),
        faculty: text(user.faculty, 120),
        badge: uid === SUPER_ADMIN_UID ? "gold" : text(user.verifiedBadge, 10),
        lastActiveAt: last,
        counts,
        score: rankScore(counts),
      };
    }));
    rows.push(...part);
  }
  rows.sort((a, b) => b.score - a.score || b.lastActiveAt - a.lastActiveAt);
  rows.forEach((row, index) => {
    row.rank = index + 1;
  });

  const result = {
    period,
    start: startMs,
    weights: RANK_WEIGHTS,
    rows,
    missing: [...missing].sort(),
    limited: uids.length >= RANK_LIMIT,
  };
  // Only keep a full answer for reuse.
  if (missing.size === 0) {
    await cacheRef.set({...result, computedAt: FieldValue.serverTimestamp()});
  }
  return {...result, computedAt: now, cached: false};
}

for (const [name, fn] of Object.entries({
  activeRanking,
  messagingStats,
  exploreAdd,
  exploreRename,
  exploreRemove,
  escalate,
  resolveEscalation,
  uploadImage,
  honorarySave,
  honoraryDelete,
  honoraryReorder,
  honoraryImport,
  moderateReport,
  restoreContent,
  marketModerateListing,
  verificationDecide,
  announcementSave,
  announcementPublish,
  announcementEnd,
  officialSetAccount,
  officialUpdateProfile,
  officialPost,
  officialPostRemove,
  saveAiConfig,
  saveLiveSpacesConfig,
})) {
  OPERATIONS.set(name, fn);
}

// ---------------------------------------------------
// CHANGE LOGS for edits made in the app itself (Campus Map
// places, Egyptian Arabic decks and notes): who changed
// what, with the old and new values.
// ---------------------------------------------------

function changeLogger(document, kind, label) {
  return onDocumentWrittenWithAuthContext({document, region: REGION}, async (event) => {
    const before = event.data && event.data.before && event.data.before.exists ? event.data.before.data() : null;
    const after = event.data && event.data.after && event.data.after.exists ? event.data.after.data() : null;
    const uid = event.authType === "system" ? "" : text(event.authId, 128);
    if (!uid) return; // server-made changes are logged where they happen
    const db = getFirestore();
    const actor = (await loadActor(db, uid)) || {uid, name: "", roleTitle: "", superAdmin: false, permissions: []};
    const id = Object.values(event.params || {}).slice(-1)[0] || "";
    const pick = (d) => (d ? Object.fromEntries(Object.entries(d).filter(([k, v]) => !/At$/.test(k) && typeof v !== "object").slice(0, 20)) : null);
    const action = !before ? "create" : !after ? "delete" : "update";
    await db.collection("adminAudit").add(auditEntry(actor, {
      action: `${kind}.${action}`,
      targetType: kind,
      targetId: String(id),
      targetName: text((after || before || {})[label], 120),
      before: pick(before),
      after: pick(after),
    }));
  });
}

exports.nubifyMapChangeLog = changeLogger("campusPlaces/{placeId}", "map", "name");
exports.nubifyDeckChangeLog = changeLogger("egyptianArabicShared/library/decks/{deckId}", "edu", "name");
exports.nubifyNoteChangeLog = changeLogger("egyptianArabicShared/library/notes/{noteId}", "edu", "front");
