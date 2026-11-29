import { cleanSocialLink, cleanSocialLinks, cleanText, cleanTranslations, reorderGallery } from './website.rules';

describe('contenido de la web', () => {
  it('limpia los textos y respeta el límite', () => {
    expect(cleanText('heroTitle', '  Picadera   dominicana ')).toBe('Picadera dominicana');
    expect(cleanText('heroTitle', '   ')).toBeNull();
    expect(cleanText('aboutText', 'Línea 1\r\nLínea 2')).toBe('Línea 1\nLínea 2');
    expect(() => cleanText('heroTitle', 'x'.repeat(91))).toThrow('máximo 90');
  });

  it('arma el enlace de una red con solo el usuario', () => {
    expect(cleanSocialLink('instagram', '@gopicadera')).toBe('https://instagram.com/gopicadera');
    expect(cleanSocialLink('tiktok', 'gopicadera')).toBe('https://tiktok.com/@gopicadera');
  });

  it('acepta la dirección completa de la misma red y la pasa a https', () => {
    expect(cleanSocialLink('facebook', 'http://www.facebook.com/GoPicadera/')).toBe('https://facebook.com/GoPicadera');
    expect(cleanSocialLink('instagram', 'instagram.com/gopicadera')).toBe('https://instagram.com/gopicadera');
  });

  it('rechaza un enlace de otro sitio', () => {
    expect(() => cleanSocialLink('instagram', 'https://evil.example.com/x')).toThrow('instagram.com');
    expect(() => cleanSocialLinks({ myspace: 'x' })).toThrow('desconocida');
  });

  it('quita las redes vacías', () => {
    expect(cleanSocialLinks({ instagram: '@a', facebook: '' })).toEqual({ instagram: 'https://instagram.com/a' });
  });

  it('el nuevo orden de la galería tiene las mismas fotos', () => {
    expect(reorderGallery(['a', 'b', 'c'], ['c', 'a', 'b'])).toEqual(['c', 'a', 'b']);
    expect(() => reorderGallery(['a', 'b'], ['a', 'x'])).toThrow();
    expect(() => reorderGallery(['a', 'b'], ['a', 'a'])).toThrow();
  });

  it('guarda solo los textos en inglés conocidos', () => {
    expect(cleanTranslations({ en: { heroTitle: ' Dominican picadera ', aboutText: '' } })).toEqual({ en: { heroTitle: 'Dominican picadera' } });
    expect(cleanTranslations({ en: {} })).toEqual({});
    expect(() => cleanTranslations({ en: { price: '1' } })).toThrow('desconocido');
  });
});
