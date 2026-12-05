# Etapa 1 · Lo que ve el ISP

Cada escenario se corre con `.\scripts\Invoke-Escenario.ps1 <nombre>` y se captura en la placa de corp del router. El router hace de ISP del usuario.

> **Cómo leer este documento:** "Qué mirar" dice dónde buscar en el resumen o en Wireshark. "Hallazgo" se completa con lo que muestran **tus** capturas, no con lo que dice la teoría. Si no coinciden, eso es lo más interesante para documentar.

## Filtros de Wireshark útiles

| Qué querés ver | Filtro |
|---|---|
| Consultas DNS en claro | `dns.flags.response == 0` |
| Inicios de TLS con su SNI | `tls.handshake.type == 1` |
| Sólo el SNI, como columna | Clic derecho en `Server Name` → *Apply as Column* |
| DNS sobre TLS | `tcp.port == 853` |
| DoH descifrado (con el `.keys` cargado) | `dns && tls` o `http2` |

---

## 1 · `1-dns-isp` — navegar normal

**Qué pasa:** el cliente le pregunta al router (10.10.10.1) por `example.com` y entra por HTTPS.

**Qué mirar:** la consulta y su respuesta en el puerto 53, y el SNI del ClientHello.

**Hallazgo:**

## 2 · `2-bloqueado` — el bloqueo del ISP

**Qué pasa:** `example.org` está en `blocked_domains`. dnsmasq contesta `0.0.0.0` y el `curl` falla.

**Qué mirar:** ¿Hay algún paquete hacia la IP real de `example.org`? ¿El bloqueo tocó el tráfico o sólo la respuesta del DNS?

**Hallazgo:**

## 3 · `3-dns-publico` — lo que mostraba el video

**Qué pasa:** el cliente le pregunta a 8.8.8.8 y entra al sitio con la IP real. El bloqueo queda esquivado.

**Qué mirar:** la consulta a 8.8.8.8 **pasa por el router**. ¿Se lee el dominio? ¿Y el SNI de la conexión HTTPS?

**Pregunta:** si el ISP quisiera bloquear también este caso, ¿qué tendría que mirar? Pensá en la sección de SNI del resumen.

**Hallazgo:**

## 4 · `4-dot` — DNS sobre TLS

**Qué pasa:** la misma consulta, pero cifrada dentro de TLS hacia el puerto 853.

**Qué mirar:** ¿El dominio consultado (`example.org`) aparece en algún lado? ¿Qué delata que esto es DNS, aunque esté cifrado?

**Hallazgo:**

## 5 · `5-doh` — DNS sobre HTTPS

**Qué pasa:** curl resuelve `example.org` preguntándole a `https://dns.google/dns-query` y después se conecta.

**Qué mirar:**
- La sección "Consultas DNS legibles": ¿está vacía? Si no lo está, ¿qué se consultó en claro y por qué hacía falta? (Pista: para hablar con `dns.google`, primero hay que saber su IP.)
- Los dos ClientHello: uno a `dns.google` y otro al sitio. ¿Qué dice el SNI del segundo?
- Con el `5-doh.keys` cargado en Wireshark: buscá la consulta DNS **dentro** del HTTPS.

**Hallazgo:**

---

## Resumen (completar al terminar)

| Escenario | ¿Esquiva el bloqueo? | ¿El ISP ve el dominio? | ¿Dónde lo ve? | ¿El ISP sabe que usás DNS alternativo? |
|---|---|---|---|---|
| 1 · DNS del ISP | — | | | |
| 2 · Bloqueado | | | | |
| 3 · DNS público en claro | | | | |
| 4 · DoT | | | | |
| 5 · DoH | | | | |
| 6 · DoH + ECH *(etapa 5)* | | | | |

**Conclusión para el usuario:**

**Conclusión para el defensor** (anticipa la etapa 2):
