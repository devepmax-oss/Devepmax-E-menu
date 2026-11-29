/**
 * Avisos push al cliente de la app de pedidos: qué decir en cada paso del pedido.
 * Funciones puras (sin base de datos) para poder probarlas.
 */

export type Lang = 'es' | 'en';

/** Hasta cuántos teléfonos siguen un mismo pedido (el cliente y, por ejemplo, su pareja). */
export const MAX_ORDER_TOKENS = 3;

const TOKEN = /^[A-Za-z0-9:_\-.]{20,4096}$/;

/** Cada entrada se guarda como "idioma|token". */
export function pushEntry(token: string, lang: string | undefined): string {
  const t = token.trim();
  if (!TOKEN.test(t)) throw new Error('Token de notificaciones inválido');
  return `${lang === 'en' ? 'en' : 'es'}|${t}`;
}

export function splitEntry(entry: string): { lang: Lang; token: string } {
  const i = entry.indexOf('|');
  if (i < 0) return { lang: 'es', token: entry };
  return { lang: entry.slice(0, i) === 'en' ? 'en' : 'es', token: entry.slice(i + 1) };
}

/** Agrega (o mueve al final) un teléfono a la lista del pedido, dejando solo los más recientes. */
export function addEntry(list: string[], entry: string, max = MAX_ORDER_TOKENS): string[] {
  const token = splitEntry(entry).token;
  const rest = list.filter((e) => splitEntry(e).token !== token);
  return [...rest, entry].slice(-max);
}

/**
 * Mensaje para un paso del pedido, o null si en ese paso no se avisa
 * (recibido: la app ya mostró "¡Pedido confirmado!"; recogido: el cliente ya lo tiene en la mano).
 */
export function stageMessage(
  stage: string,
  fulfillment: string,
  number: number,
  restaurant: string,
  lang: Lang,
): { title: string; body: string } | null {
  const t = (es: string, en: string) => (lang === 'en' ? en : es);
  const delivery = fulfillment === 'DELIVERY';
  switch (stage) {
    case 'preparing':
      return { title: restaurant, body: t(`Tu pedido #${number} está en la cocina.`, `Your order #${number} is being prepared.`) };
    case 'ready':
      return delivery
        ? { title: restaurant, body: t(`Tu pedido #${number} está listo y sale en un momento.`, `Your order #${number} is ready and will leave shortly.`) }
        : { title: restaurant, body: t(`¡Tu pedido #${number} está listo! Pasa a recogerlo.`, `Your order #${number} is ready! Come pick it up.`) };
    case 'on_the_way':
      return { title: restaurant, body: t(`Tu pedido #${number} va en camino 🛵`, `Your order #${number} is on the way 🛵`) };
    case 'completed':
      return delivery ? { title: restaurant, body: t(`Tu pedido #${number} fue entregado. ¡Buen provecho!`, `Your order #${number} was delivered. Enjoy!`) } : null;
    case 'cancelled':
      return { title: restaurant, body: t(`Tu pedido #${number} fue cancelado. Si tienes dudas, llámanos.`, `Your order #${number} was cancelled. Call us if you have questions.`) };
    default:
      return null;
  }
}
