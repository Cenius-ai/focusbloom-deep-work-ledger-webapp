## Seed command: creates the schema (if needed) and the demo ledger, then exits.
## It never starts the HTTP server, so it can run while the app is stopped or
## before the first boot.

import ../src/config, ../src/db, ../src/seed

loadDotEnv()
let path = databasePath()
let database = initDatabase(path)
let summary = seedDemo(database)

echo "[seed] database: " & path
echo "[seed] demo user: " & (if summary.createdUser: "created" else: "already present")
echo "[seed] projects: " & $summary.projectCount
echo "[seed] focus sessions: " & $summary.sessionCount
echo "[seed] done — demo account: " & DemoEmail & " (password shown on the login page)"

database.close()
