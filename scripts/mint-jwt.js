const jwt = require("jsonwebtoken");
const secret = process.env.JWT_SECRET || "change-me-local-secret";
const role = process.argv[2] || "viewer";
const roomId = process.argv[3] || "room1";
console.log(jwt.sign({ sub: "local-dev-user", role, roomId }, secret, { expiresIn: "12h" }));
