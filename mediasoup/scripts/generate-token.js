import jwt from 'jsonwebtoken';
import dotenv from 'dotenv';
import path from 'path';
import { fileURLToPath } from 'url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
dotenv.config({ path: path.join(__dirname, '../.env') });

const secret = process.env.JWT_SECRET || 'change-me-local-secret';
const role = process.argv[2] || 'broadcaster';

const token = jwt.sign({ role }, secret);

console.log(`\n🔑 New ${role.toUpperCase()} Token:`);
console.log('------------------------------------------------------------');
console.log(token);
console.log('------------------------------------------------------------\n');
