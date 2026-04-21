# YohPal Prototype Compile-and-Run Pack

This repository contains the complete local setup for evaluating the YohPal WebRTC and streaming prototype. It merges all critical components into a unified Docker and Flutter environment.

## What's Included
- **Mediasoup + WebSocket Server**: Handles WebRTC signaling and media routing.
- **CoTURN**: Configured for local STUN/TURN traversal.
- **Nginx Proxy**: Terminates TLS and WSS, routing traffic securely to the stack.
- **Browser Test Client**: An HTML/JS client to verify video streaming locally.
- **Flutter Client**: The Flutter Broadcaster and Viewer prototype applications.
- **Automation Scripts**: Scripts for fast setup, bootstrapping, and JWT token generation.

## 🚀 Quick Setup Instructions

### 1. Configure the Environment
The system needs to know your local IP address for WebRTC NAT traversal.
1. Find your machine's LAN IP address (e.g., `192.168.1.10`).
   - *Mac/Linux*: Run `ifconfig` or `ip a`
2. Copy the sample environment file:
   ```bash
   cp .env.example .env
   ```
3. Edit `.env` and set both `ANNOUNCED_IP` and `LAN_IP` to your exact LAN IP address.

### 2. Generate TLS Certificates
WebRTC requires secure contexts (HTTPS/WSS). Generate local self-signed certificates:
```bash
./scripts/generate_certs.sh
```

### 3. Install Dependencies
Run the bootstrap script to automatically install all required `npm` and `flutter` packages:
```bash
./scripts/bootstrap_all.sh
```
*(If you encounter issues, ensure you have Node.js and Flutter installed.)*

### 4. Build and Run the Stack
Start the server infrastructure using Docker Compose:
```bash
docker compose up --build
```
> **Note**: This exposes multiple ports, including `9443` for HTTPS, `9000` for HTTP, and UDP ports `20000-20050` for Mediasoup ICE traffic.

### 5. Access the Web Test Client
You can verify the setup right in your browser (accept the self-signed certificate warning):
- **Web Client**: `https://<YOUR_LAN_IP>:9443/test-client/`
- **Health Check**: `https://<YOUR_LAN_IP>:9443/health`

### 6. Authenticate and Run the App
To stream or view video, you need a JWT token. Generate one via:
```bash
npm run token -- broadcaster room1
# Or directly: node scripts/mint-jwt.js broadcaster room1
```
Use this token in the HTML Test Client or the Flutter app. Run the Flutter app from the `flutter_client` directory targeting your preferred device (e.g. an Android phone or macOS desktop).

## 🧪 Testing & Verification
We have provided a detailed, step-by-step [Smoke Test Checklist](./docs/SMOKE_TEST_CHECKLIST.md) to help ensure everything is correctly hooked up before proceeding with mobile device testing.

> **Important**: This is a prototype scaffold. Ensure firewalls allow the specified UDP (`20000-20050`) and TCP ports for full functionality across devices on your network.
