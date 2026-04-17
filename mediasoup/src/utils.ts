import os from 'node:os';

export function getLocalIp(): string {
  const ifaces = os.networkInterfaces();
  for (const name of Object.keys(ifaces)) {
    const ifaceList = ifaces[name];
    if (!ifaceList) continue;
    
    for (const iface of ifaceList) {
      if (iface.family === 'IPv4' && !iface.internal) {
        return iface.address;
      }
    }
  }
  return '127.0.0.1';
}

export function clone<T>(obj: T): T {
  return JSON.parse(JSON.stringify(obj));
}
