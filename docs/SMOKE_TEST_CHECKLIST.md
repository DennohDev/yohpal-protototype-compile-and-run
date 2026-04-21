# Smoke Test Checklist

## Setup
- [ ] `.env` created from `.env.example`
- [ ] `ANNOUNCED_IP` set to host LAN IP
- [ ] `LAN_IP` set to host LAN IP
- [ ] certs generated
- [ ] bootstrap script completed

## Docker stack
- [ ] `docker compose up --build` succeeds
- [ ] `https://<LAN_IP>:9443/health` returns ok
- [ ] WSS endpoint reachable at `wss://<LAN_IP>:9443/ws`
- [ ] TURN reachable at `turn:<LAN_IP>:3478`

## Browser test client
- [ ] browser can open `/test-client/`
- [ ] local camera preview works
- [ ] JWT accepted on joinRoom
- [ ] router RTP capabilities returned

## Flutter broadcaster
- [ ] app launches
- [ ] local preview works
- [ ] Go Live path reaches server

## Flutter viewer
- [ ] app launches
- [ ] Watch path reaches server
- [ ] producer list loads
- [ ] consumer resume path executes

## Lifecycle
- [ ] producerClosed event received on viewer side
- [ ] viewerCount changes on join/leave
