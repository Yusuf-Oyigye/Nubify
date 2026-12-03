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

