# META

Metas de ahorro personales y compartidas. Interfaz monocromática, responsive, sin dependencias ni servidores de aplicación. Los ingresos son registros de ahorro, no transferencias bancarias.

## Configuración

Cada instalación puede utilizar su propio proyecto de Supabase. No hay claves ni contraseñas integradas en el código.

1. En [Supabase](https://supabase.com/dashboard) crea un proyecto Free nuevo (verifica el coste y las cuotas de tu organización antes de aceptar).
2. Abre **SQL Editor**, crea una consulta y ejecuta el contenido completo de [schema.sql](schema.sql) una sola vez en ese proyecto vacío. Crea las cuatro tablas y las políticas RLS de META. No lo ejecutes en una base ajena.
3. En **Authentication > Users > Add user > Create new user**, crea una cuenta confirmada por persona. Si prefieres iniciar sesión con un nombre de usuario, utiliza el formato `nombre@metas.example.com` (correo interno ficticio; no permite recuperación por correo). También puedes usar correos reales e iniciar sesión con el correo completo. Usa contraseñas únicas de al menos 8 caracteres. Desactiva el registro público en Authentication > Sign In / Providers.
4. En SQL Editor, autoriza a los usuarios que hayas creado. Sustituye los correos por los reales si son diferentes:
   ```sql
   insert into public.profiles (id, username)
   select id, split_part(email, '@', 1)
   from auth.users
   where email in ('crissmzs@metas.example.com', 'naomi@metas.example.com')
   on conflict (id) do nothing;
   ```
   Los nombres deben ser únicos y contener de 3 a 32 letras minúsculas, números o guiones bajos. Para otros correos, asigna manualmente un nombre compatible al perfil.
5. En Supabase abre **Connect** o **Settings > API Keys** y copia Project URL y la clave **publishable** (`sb_publishable_...`). No uses `service_role`, `sb_secret_` ni la contraseña de PostgreSQL.
6. Abre la aplicación, pulsa **Credenciales**, pega ambos valores y pulsa **Guardar conexión**. Inicia sesión con tu usuario y contraseña. La configuración se guarda en el navegador; repite en cada dispositivo. Dos colaboradores deben utilizar el mismo proyecto para compartir metas. La aplicación valida URLs oficiales HTTPS de Supabase y claves publishable.

## Publicación gratuita con GitHub Pages

Sube o haz fork de este repositorio público, abre **Settings > Pages**, selecciona **Deploy from a branch**, rama `main`, carpeta `/ (root)`, y guarda. GitHub mostrará la URL de tu sitio cuando termine el despliegue. El código es público pero la base exige autenticación y aplica RLS. Nunca guardes claves secretas ni datos personales en Git.

## Uso

- Crea una meta con +, un título, una cantidad en MXN y los colaboradores que elijas.
- Cada miembro puede ver la meta, registrar su aportación y consultar el historial.
- Las metas sin colaboradores son privadas.
- Cambiar de proyecto cierra la sesión local. No se hace polling periódico ni se usa Realtime.

## Seguridad y mantenimiento

RLS está habilitado para todas las tablas; la lista de perfiles se limita a usuarios autorizados. La función de creación de metas es transaccional. Antes de introducir datos reales, comprueba con dos cuentas que una meta personal no es visible para la otra cuenta. No compartas tu contraseña ni tu token de sesión. Los registros se guardan en tu Supabase, no en GitHub Pages. Las cuotas gratuitas pueden variar o compartirse entre proyectos de la organización.

[Documentación de claves API](https://supabase.com/docs/guides/api/api-keys) · [RLS](https://supabase.com/docs/guides/database/postgres/row-level-security) · [GitHub Pages](https://docs.github.com/en/pages/getting-started-with-github-pages/configuring-a-publishing-source-for-your-github-pages-site)
