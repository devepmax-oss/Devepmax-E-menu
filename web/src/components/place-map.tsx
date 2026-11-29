'use client';

import 'leaflet/dist/leaflet.css';
import type { Map as LeafletMap } from 'leaflet';
import { useEffect, useRef } from 'react';

const STORE = `<div style="width:48px;height:48px;border-radius:999px;background:var(--brand);border:4px solid var(--bg);display:flex;align-items:center;justify-content:center;box-shadow:0 10px 24px rgba(0,0,0,.45)"><svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="var(--on-brand)" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"><path d="M3 9l1.5-5h15L21 9"/><path d="M4 9v11h16V9"/><path d="M9 20v-6h6v6"/></svg></div>`;

/**
 * Mapa del local (OpenStreetMap, gratis y sin clave). Fijo: no se mueve con la rueda del
 * mouse para no atrapar el scroll de la página.
 */
export function PlaceMap({ lat, lng, label, offsetX = 0 }: { lat: number; lng: number; label: string; offsetX?: number }) {
  const box = useRef<HTMLDivElement>(null);
  const map = useRef<LeafletMap | null>(null);

  useEffect(() => {
    let cancelled = false;
    import('leaflet').then((L) => {
      if (cancelled || !box.current || map.current) return;
      const m = L.map(box.current, { zoomControl: false, attributionControl: true, scrollWheelZoom: false, dragging: false, doubleClickZoom: false, touchZoom: false, keyboard: false });
      L.tileLayer('https://tile.openstreetmap.org/{z}/{x}/{y}.png', {
        maxZoom: 19,
        attribution: '&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a>',
      }).addTo(m);
      L.marker([lat, lng], { icon: L.divIcon({ html: STORE, className: '', iconSize: [48, 48], iconAnchor: [24, 24] }), keyboard: false }).addTo(m);
      m.setView([lat, lng], 16);
      // Con la tarjeta encima a la izquierda, el pin se corre a la derecha.
      if (offsetX) m.panBy([-offsetX, 0], { animate: false });
      map.current = m;
      setTimeout(() => m.invalidateSize(), 50);
    });
    return () => {
      cancelled = true;
      map.current?.remove();
      map.current = null;
    };
  }, [lat, lng, offsetX]);

  return <div ref={box} className="absolute inset-0 z-0" role="img" aria-label={label} />;
}
