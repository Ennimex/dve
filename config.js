/* ============================================================
   CONFIGURACIÓN · lo único que se edita al publicar
   VERSION      : identificador que aparece en el encabezado y en la memoria.
   SUPABASE_URL : Supabase → Project Settings → API → Project URL
   SUPABASE_KEY : Supabase → Project Settings → API → anon public (es pública por diseño;
                  solo permite llamar las funciones del esquema.sql)
   Si las dos quedan vacías, la página corre en MODO DEMOSTRACIÓN (datos en memoria).
   NUNCA pongas aquí la clave secret / service_role ni la contraseña de la base:
   este archivo es público en el repositorio y en GitHub Pages.
   ============================================================ */
export const VERSION = "v1.1 · 2026-12-01";
export const SUPABASE_URL = "https://bltmhqnatmmfglzvyyma.supabase.co";
export const SUPABASE_KEY = "sb_publishable_6_fmggbquVSbW73YPfhWcw_9yr8g4VP";
