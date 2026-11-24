# Tarea 3.2: Trabajando con Pods (obligatoria)

[← Volver al índice](../README.md) · [Repasar tema: 3. Pods](../docs/3.md) · [Chuleta rápida](../chuleta.md)

En esta actividad crearás un Pod que ejecuta un servidor web con una página
estática. Sigue estos pasos:

1. Crea un manifiesto YAML (por ejemplo, [`tarea32.yaml`](tarea32.yaml)) para un Pod que:
   - use la imagen `iesgn/test_web:latest`;
   - tenga un nombre distinto para el Pod y para el contenedor;
   - incluya una etiqueta en la descripción del Pod.
2. Crea el Pod y comprueba que está en ejecución.
3. Consulta la información detallada del Pod.
4. Accede al Pod de forma interactiva y comprueba los ficheros del
   `DocumentRoot`, situado en `/usr/local/apache2/htdocs/`.
5. Configura un `port-forward` desde el puerto `8888` de `localhost` al puerto
   `80` del Pod y accede a la aplicación desde un navegador.
6. Consulta los logs del Pod y comprueba que registran los accesos realizados.
7. Elimina el Pod y verifica que ya no existe.

## Entrega

Entrega un único archivo comprimido con estas seis capturas de pantalla:

1. El manifiesto YAML del Pod (`pantallazo1.jpg`).
2. La comprobación de que el Pod se ha creado (`pantallazo2.jpg`).
3. La información detallada del Pod (`pantallazo3.jpg`).
4. El fichero `index.html` del `DocumentRoot` (`pantallazo4.jpg`).
5. La aplicación abierta en el navegador mediante `port-forward`
   (`pantallazo5.jpg`).
6. Los logs de acceso del Pod (`pantallazo6.jpg`).

Nombra el archivo `Tarea_2.2_Nombre_Y_PrimerApellido.zip`. La actividad se
evalúa según se entreguen las capturas solicitadas y su contenido sea original.
