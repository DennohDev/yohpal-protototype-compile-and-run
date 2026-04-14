# YohPal Prototype Compile-and-Run Pack

This repo merges:
- corrected local Docker prototype stack
- mediasoup + ws server scaffold
- coturn config
- nginx TLS/WSS proxy
- browser test client
- Flutter broadcaster/viewer prototype app
- setup scripts
- local run scripts
- smoke-test checklist

## Quick Start
1. Copy `.env.example` to `.env`
2. Set `ANNOUNCED_IP` and `LAN_IP`
3. Run `./scripts/generate_certs.sh`
4. Run `./scripts/bootstrap_all.sh`
5. Run `docker compose up --build`
6. Mint a JWT with `node scripts/mint-jwt.js broadcaster room1`
7. Run Flutter app from `flutter_client`

## Important
This is a compile-and-run prototype scaffold. Final mediasoup/Flutter interop still needs device testing.
