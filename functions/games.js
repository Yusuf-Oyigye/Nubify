"use strict";
//===================================================
// NUBIFY GAMES (server side)
//
// nubifyGameFinished: when a table in gameTables/{id}
// becomes "finished", every player's leaderboard rows are
// updated once: gameStats/{game}_{uid} (the whole game) and
// gameStats/{game}-{mode}_{uid} (one board per game mode,
// e.g. pool-eightBall and pool-points):
//   played, wins, losses, points (score + 10 for a win),
//   streak, bestStreak, and this week's wins and points.
// The app can only read gameStats, so nobody can give
// themselves wins.
//===================================================

const {onDocumentUpdated} = require("firebase-functions/v2/firestore");
const {logger} = require("firebase-functions");
const {getFirestore, FieldValue} = require("firebase-admin/firestore");

const REGION = "europe-west1";
const WIN_BONUS = 10;

const db = () => getFirestore();

/** ISO week, e.g. 2026-W49 (the app uses the same). */
function weekKey(when) {
  const day = new Date(Date.UTC(
      when.getUTCFullYear(), when.getUTCMonth(), when.getUTCDate()));
  const weekday = day.getUTCDay() || 7;
  // Thursday of this week decides the year.
  day.setUTCDate(day.getUTCDate() + 4 - weekday);
  const yearStart = new Date(Date.UTC(day.getUTCFullYear(), 0, 1));
  const week = Math.ceil(((day - yearStart) / 86400000 + 1) / 7);
  return `${day.getUTCFullYear()}-W${String(week).padStart(2, "0")}`;
}

async function person(uid) {
  try {
    const snap = await db().collection("users").doc(uid).get();
    const data = snap.data() || {};
    const fullName = String(data.fullName || "").trim();
    const username = String(data.username || "").trim();
    return {
      name: fullName || username || "Player",
      photoUrl: String(data.photoUrl || ""),
    };
  } catch (error) {
    return {name: "Player", photoUrl: ""};
  }
}

exports.nubifyGameFinished = onDocumentUpdated(
    {
      document: "gameTables/{tableId}",
      region: REGION,
      timeoutSeconds: 60,
      memory: "256MiB",
    },
    async (event) => {
      const before = (event.data && event.data.before.data()) || {};
      const after = (event.data && event.data.after.data()) || {};
      if (after.status !== "finished" || before.status === "finished") {
        return;
      }

      const tableRef = event.data.after.ref;
      const game = String(after.game || "pool");
      const mode = String(after.mode || "").trim();
      // One board for the game, and one for this mode of it.
      const boards = mode ? [game, `${game}-${mode}`] : [game];
      const players = Array.isArray(after.players) ?
        after.players.map(String) : [];
      const winner = after.winnerId ? String(after.winnerId) : null;
      const scores = after.finalScores || {};
      const week = weekKey(new Date());

      // Who actually played: a player who left still counts
      // as a game played (and lost).
      if (players.length < 2) return;

      try {
        await db().runTransaction(async (tx) => {
          const table = await tx.get(tableRef);
          if ((table.data() || {}).statsRecorded === true) return;

          // Every read happens before any write.
          const rows = [];
          boards.forEach((board) => {
            players.forEach((uid, i) => {
              rows.push({
                board,
                uid,
                i,
                ref: db().collection("gameStats").doc(`${board}_${uid}`),
              });
            });
          });
          const snaps = await Promise.all(rows.map((row) => tx.get(row.ref)));
          const people = await Promise.all(players.map(person));

          rows.forEach(({board, uid, i, ref}, n) => {
            const old = snaps[n].exists ? snaps[n].data() : {};
            const won = winner === uid;
            const lost = winner !== null && !won;
            const score = Number(scores[uid] || 0);
            const earned = Math.max(0, score) + (won ? WIN_BONUS : 0);
            const sameWeek = old.weekKey === week;
            const streak = won ? Number(old.streak || 0) + 1 : 0;

            tx.set(ref, {
              uid,
              game: board,
              name: people[i].name,
              photoUrl: people[i].photoUrl,
              played: Number(old.played || 0) + 1,
              wins: Number(old.wins || 0) + (won ? 1 : 0),
              losses: Number(old.losses || 0) + (lost ? 1 : 0),
              points: Number(old.points || 0) + earned,
              streak,
              bestStreak: Math.max(Number(old.bestStreak || 0), streak),
              weekKey: week,
              weekWins: (sameWeek ? Number(old.weekWins || 0) : 0) +
                (won ? 1 : 0),
              weekPoints: (sameWeek ? Number(old.weekPoints || 0) : 0) +
                earned,
              lastPlayedAt: FieldValue.serverTimestamp(),
              updatedAt: FieldValue.serverTimestamp(),
            }, {merge: true});
          });

          tx.update(tableRef, {statsRecorded: true});
        });
      } catch (error) {
        logger.error("Game stats failed", {
          tableId: event.params.tableId,
          message: error.message,
        });
      }
    },
);


//===================================================
// NO GAME STAYS "LIVE" FOREVER
//
// nubifyGameSweep (every 2 minutes):
//   Playing: when nothing has happened at a table for 5
//   minutes, the player whose turn it is is taken out of the
//   game and loses. With one player left the game ends (and
//   nubifyGameFinished records it). With more, the next
//   player goes, and the check repeats.
//   Waiting: a table nobody starts within 15 minutes is
//   closed.
// While someone's app is open, the app already passes turns
// that run out and takes out players away for 5 minutes;
// this catches tables where everyone has gone.
//===================================================

const {onSchedule} = require("firebase-functions/v2/scheduler");
const {Timestamp} = require("firebase-admin/firestore");
const {removePlayer, TURN_SECONDS} = require("./game_rules");

const AWAY_MS = 5 * 60 * 1000;
const WAITING_MS = 15 * 60 * 1000;

function millis(value) {
  return value && typeof value.toMillis === "function" ? value.toMillis() : 0;
}

async function sweepPlaying(now) {
  const tables = await db().collection("gameTables")
      .where("status", "==", "playing").get();
  let removed = 0;
  for (const doc of tables.docs) {
    if (now - millis(doc.get("updatedAt")) < AWAY_MS) continue;
    try {
      await db().runTransaction(async (tx) => {
        const snap = await tx.get(doc.ref);
        const table = snap.data() || {};
        if (table.status !== "playing" ||
            now - millis(table.updatedAt) < AWAY_MS) {
          return;
        }
        const game = String(table.game || "pool");
        const state = table.state || {};
        const late = String(state.turn || "");
        const result = late ? removePlayer(game, state, late) : null;
        if (!result) {
          tx.update(doc.ref, {
            status: "cancelled",
            updatedAt: FieldValue.serverTimestamp(),
          });
          return;
        }
        const update = {
          "state": result.state,
          "updatedAt": FieldValue.serverTimestamp(),
          "turnDeadline": Timestamp.fromMillis(
              now + (TURN_SECONDS[game] || 60) * 1000),
          [`away.${late}`]: FieldValue.delete(),
        };
        if (result.finished) {
          update.status = "finished";
          update.winnerId = result.winner;
          update.finishedAt = FieldValue.serverTimestamp();
          update.finalScores = result.scores;
        }
        tx.update(doc.ref, update);
        removed++;
      });
    } catch (error) {
      logger.error("Game sweep failed", {tableId: doc.id, message: error.message});
    }
  }
  return removed;
}

async function sweepWaiting(now) {
  const tables = await db().collection("gameTables")
      .where("status", "==", "waiting").get();
  let closed = 0;
  for (const doc of tables.docs) {
    const last = millis(doc.get("updatedAt")) || millis(doc.get("createdAt"));
    if (now - last < WAITING_MS) continue;
    try {
      await doc.ref.update({
        status: "cancelled",
        updatedAt: FieldValue.serverTimestamp(),
      });
      closed++;
    } catch (error) {
      logger.error("Waiting table not closed", {
        tableId: doc.id,
        message: error.message,
      });
    }
  }
  return closed;
}

// Live Spaces' safety net shares this 2-minute job (no
// extra paid scheduler job), once it is switched on.
const liveSpaces = process.env.NUBIFY_WITH_LIVE_SPACES === "1" ? require("./huddles") : null;

exports.nubifyGameSweep = onSchedule(
    {
      schedule: "every 2 minutes",
      region: REGION,
      timeoutSeconds: 120,
      memory: "256MiB",
      ...(liveSpaces ? {secrets: liveSpaces.liveSpacesSecrets} : {}),
    },
    async () => {
      const now = Date.now();
      if (liveSpaces) {
        try {
          await liveSpaces.runHuddleMaintenance();
        } catch (error) {
          logger.warn("Live Spaces sweep failed", error);
        }
      }
      const removed = await sweepPlaying(now);
      const closed = await sweepWaiting(now);
      if (removed || closed) {
        logger.info("Game sweep", {removed, closed});
      }
    },
);
