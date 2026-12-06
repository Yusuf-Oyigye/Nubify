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

const {onCall, HttpsError} = require("firebase-functions/v2/https");
const {onSchedule} = require("firebase-functions/v2/scheduler");
const {logger} = require("firebase-functions");
const {getFirestore, FieldValue, Timestamp} = require("firebase-admin/firestore");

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

  return db.runTransaction(async (tx) => {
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

  return db.runTransaction(async (tx) => {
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
    return {auditId: auditRef.id};
  });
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

  return db.runTransaction(async (tx) => {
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
    return {auditId: auditRef.id};
  });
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

exports.nubifyAdminAction = onCall({region: REGION}, async (request) => {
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

