# Local Run Guide

## Order
1. `cp .env.example .env`
2. edit `.env`
3. `./scripts/generate_certs.sh`
4. `./scripts/bootstrap_all.sh`
5. `docker compose up --build`
6. `node scripts/mint-jwt.js broadcaster room1`
7. open browser test client or run Flutter app

## Notes
- Best on Linux host
- Trust the self-signed certificate on devices
- For physical devices, use LAN IP, never localhost
