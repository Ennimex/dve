# DVE · Directorio de Ventas Estudiantil

Página web donde los estudiantes que venden algo en el campus (comida, bebidas, otros productos) publican **qué venden, cuánto cuesta, dónde lo entregan y hasta qué hora**. Los compradores ven todo en un solo lugar y apartan por WhatsApp.

**Qué prueba este PMV:** que con las ventas del día reunidas en un listado revisado, los compradores encuentren lo que hay y aparten, y cuánto trabajo manual le cuesta a la bina operarlo. Para medirlo se registran dos datos: los toques de «Apartar» de cada oferta y los minutos de ayuda que anota la bina al revisar.

Piloto: UTHH · Integradora 10° A, Bina 01 · versión actual: **v1.0** (ver [VERSIONES.md](VERSIONES.md)).

> **Aviso:** DVE es un proyecto estudiantil independiente. **No es un servicio oficial de la universidad.** El DVE no verifica productos ni pagos: la compra se acuerda entre estudiantes.

---

## Cómo se usa (4 pasos)

1. **El vendedor publica.** En «Vender hoy» escribe su código y PIN, y llena producto, precio, lugar, hora de cierre y WhatsApp. La oferta queda *pendiente*.
2. **La bina revisa y publica.** En «Bina», con la clave del equipo, revisa que la oferta esté completa, anota los minutos de ayuda y la publica (o la rechaza).
3. **El comprador aparta por WhatsApp.** En «Comprar» ve las ofertas vigentes y toca «Apartar por WhatsApp», que abre un chat con el vendedor.
4. **La oferta se retira.** Desaparece sola a la hora de cierre, o antes si el vendedor toca «Ya se acabó» en «Mis ofertas de hoy».

## Cómo está hecho

- **Página estática** (`index.html` + `config.js`) servida por GitHub Pages. No hay servidor propio.
- **Base de datos en Supabase** (PostgreSQL), definida completa en [`esquema.sql`](esquema.sql).
- **La página solo llama funciones RPC.** Las tablas tienen RLS activado sin políticas y los permisos revocados, así que la página no puede leerlas ni escribirlas directamente. Cada función valida el código + PIN del vendedor o la clave de la bina y devuelve solo lo necesario. El PIN y la clave se guardan como hash (bcrypt).
- **El teléfono nunca se lista.** El listado público no incluye teléfonos. La función `apartar` devuelve solo el enlace de WhatsApp de una oferta vigente y registra el toque sin identificar al comprador. El CSV de la bina sale sin teléfonos.
- **La hora la pone la base.** La hora de envío, la fecha y la vigencia de cada oferta las calcula PostgreSQL en hora del centro de México; el vendedor no puede fijarlas.
- **Clave pública por diseño.** `config.js` contiene la clave publicable de Supabase (`sb_publishable_...`), que solo permite llamar las funciones del esquema. La clave secret / service_role y la contraseña de la base **nunca** van en este repositorio.
- **Modo demostración.** Si `SUPABASE_URL` y `SUPABASE_KEY` quedan vacías en `config.js`, la página funciona sin base, con datos ficticios en memoria y una franja roja que lo indica.

## Acceso para revisión

- **Página:** https://ennimex.github.io/dve/
- **Código de vendedor de demostración:** `DEMO1`
- **PIN de `DEMO1` y clave de la bina:** se comunican por el canal privado del equipo; no se publican aquí.

Las ofertas de `DEMO1` aparecen con la etiqueta **DEMO**: son de demostración, no ventas reales, y no cuentan en los resultados del piloto.

## Ruta de demostración

1. Abre la página. Estás en **Comprar**: verás las ofertas vigentes o un aviso de que no hay ninguna.
2. Ve a **Vender hoy**. Escribe `DEMO1` y el PIN.
3. Llena el formulario: producto (por ejemplo, «Galletas de avena»), precio, una hora de cierre **posterior a la actual**, lugar y un WhatsApp de 10 dígitos de alguien del equipo. Marca la casilla y toca **Publicar hoy**. Aparece «Recibido a las HH:MM».
4. Toca **Ver mis ofertas**: la oferta aparece como *pendiente*.
5. Ve a **Bina**. Escribe la clave del equipo y una inicial en «Quién revisa», y toca **Entrar**. La oferta aparece en «Por revisar».
6. Escribe los minutos de ayuda (por ejemplo, `0`) y toca **Publicar**.
7. Regresa a **Comprar** (o toca **Actualizar**). La oferta aparece con la etiqueta DEMO. Toca **Apartar por WhatsApp**: se abre el chat con el mensaje ya escrito.
8. En **Bina**, toca **Entrar** de nuevo: la oferta publicada muestra sus «toques de apartar». Toca **Descargar registro del día** para bajar el CSV.
9. En **Vender hoy**, toca **Ver mis ofertas** y luego **Ya se acabó**. La oferta queda *retirada* y desaparece de Comprar.

## Desplegarlo desde cero

1. **Crea un proyecto** en [supabase.com](https://supabase.com).
2. **Carga el esquema.** En Supabase → SQL Editor → New query, pega todo `esquema.sql` y toca Run.
3. **Fija una clave propia para la bina.** El esquema deja una clave provisional que es pública (está escrita en este repositorio), así que reemplázala siempre:
   ```sql
   select public.fijar_clave_bina('una-clave-que-solo-sepa-el-equipo');
   ```
4. **Da de alta a los vendedores**, cada uno con un PIN de 4 dígitos:
   ```sql
   select public.alta_vendedor('V01', 'NNNN');
   ```
   Llamarla otra vez con el mismo código cambia el PIN. Hazlo también con `DEMO1`, porque su PIN provisional está escrito en `esquema.sql`.
5. **Llena `config.js`** con la Project URL y la clave publicable (Supabase → Project Settings → API). Nunca pongas ahí la clave secret / service_role.
6. **Activa GitHub Pages.** En el repositorio: Settings → Pages → Source: «Deploy from a branch» → rama `main`, carpeta `/ (root)` → Save. En uno o dos minutos la página queda en `https://<usuario>.github.io/dve/`.

**Para probar en tu computadora:** abrir `index.html` con doble clic no funciona, porque el navegador bloquea cargar `config.js` como módulo desde un archivo local. Levanta un servidor en la carpeta del repositorio:

```
python -m http.server 8000
```

y abre http://localhost:8000.

## Límites conocidos de la v1.0

- **Alta manual de vendedores:** la bina los registra uno por uno desde el SQL Editor de Supabase.
- **Revisión manual:** cada oferta espera a que alguien de la bina la publique.
- **El CSV de la bina es manual:** hay que descargarlo con el botón; no hay respaldo ni envío automático.
- **Sin cuentas de comprador:** no hay historial, favoritos ni avisos para quien compra.
- **Solo el día en curso:** las ofertas valen para hoy, y el enlace de WhatsApp asume números de México (+52).
- **PIN de 4 dígitos sin límite de intentos:** suficiente para un piloto con pocos vendedores conocidos, no para un uso abierto.

## Archivos

| Archivo | Qué es |
|---|---|
| `index.html` | La página: vistas Comprar, Vender hoy y Bina. |
| `config.js` | Versión, URL de Supabase y clave publicable. Lo único que se edita al publicar. |
| `esquema.sql` | Tablas, funciones RPC y permisos de la base. |
| `VERSIONES.md` | Historial de versiones publicadas. |
| `.nojekyll` | Hace que GitHub Pages sirva los archivos tal cual. |
