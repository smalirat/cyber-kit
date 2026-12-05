# 🛡️ Cyber Kit — Portfolio de Ciberseguridad

> <Tu nombre> · <Rol objetivo, p. ej. "Detection Engineer / Purple Team"> · <Ciudad, país>
> [LinkedIn](#) · [Blog](#) · [Email](#)

Portfolio práctico organizado en 6 ramas. Cada proyecto es reproducible, está documentado y combina código propio, integración de herramientas open source y contribuciones a terceros.

## ⭐ Proyectos destacados

| Proyecto | Rama | Qué demuestra | Estado |
|---|---|---|---|
| [Detection-as-Code](#) | Blue Team | Reglas Sigma + CI + cobertura ATT&CK | 🔜 |
| [Kill chain en AD (purple)](#) | Red Team | Ataque a AD con una detección por cada paso | 🔜 |
| [Pipeline DevSecOps](#) | AppSec | Seguridad integrada en la CI/CD | 🔜 |

## 🧪 Laboratorio

Todo corre sobre un [homelab reproducible](homelab/) (IaC): red segmentada, Active Directory, Linux, SIEM y máquina atacante.

## 📂 Proyectos por rama

Leyenda de estado: ✅ terminado · 🚧 en curso · 🔜 planificado
Leyenda de origen: **P** propio · **I** integración de terceros · **C** contribución upstream

### 0. Homelab
| # | Proyecto | Tipo | Origen | Estado |
|---|---|---|---|---|
| 0.1 | [Red segmentada y router-firewall](homelab/) | LAB | P | ✅ |
| 0.2 | [Dominio Active Directory](homelab/) | LAB | P | ✅ |
| 0.3 | [Stack de monitoreo](homelab/) | LAB | I | ✅ |
| 0.4 | [Zona atacante y objetivos](homelab/) | OSS | I | ✅ |

### 1. Ofensiva (Red Team)
| # | Proyecto | Tipo | Origen | Estado |
|---|---|---|---|---|
| 1.1 | [Write-ups](#) | LAB | P | 🔜 |
| 1.2 | [Pentest de Juice Shop](#) | REPORT | P | 🔜 |
| 1.3 | [Phishing simulado](#) | LAB | I | 🔜 |
| 1.4 | [Kill chain en AD](#) | LAB+DETECT | I | 🔜 |
| 1.5 | [Herramienta de recon](#) | TOOL | P | 🔜 |

### 2. Defensiva (Blue Team)
| # | Proyecto | Tipo | Origen | Estado |
|---|---|---|---|---|
| 2.1 | [Operación SOC](#) | LAB | I | 🔜 |
| 2.2 | [Detection-as-Code](#) | DETECT | P+I | 🔜 |
| 2.3 | [Respuesta a incidentes](#) | REPORT | P | 🔜 |
| 2.4 | [Threat hunting](#) | LAB | P | 🔜 |
| 2.5 | [Pipeline de threat intel](#) | TOOL | P | 🔜 |

### 3. Forense y análisis
| # | Proyecto | Tipo | Origen | Estado |
|---|---|---|---|---|
| 3.1 | [Forense de disco y memoria](#) | REPORT | P | 🔜 |
| 3.2 | [Análisis de malware](#) | REPORT+DETECT | P | 🔜 |
| 3.3 | [Ingeniería inversa](#) | LAB | P | 🔜 |
| 3.4 | [Artefactos de Velociraptor](#) | OSS | C | 🔜 |

### 4. Seguridad de aplicaciones y desarrollo
| # | Proyecto | Tipo | Origen | Estado |
|---|---|---|---|---|
| 4.1 | [Modelado de amenazas](#) | REPORT | P | 🔜 |
| 4.2 | [Pipeline DevSecOps](#) | TOOL | P+I | 🔜 |
| 4.3 | [Seguridad de APIs](#) | LAB | P | 🔜 |
| 4.4 | [Supply chain segura](#) | OSS | I | 🔜 |
| 4.5 | [Red teaming de LLMs](#) | LAB+TOOL | P+I | 🔜 |

### 5. Infraestructura, identidad y sistemas
| # | Proyecto | Tipo | Origen | Estado |
|---|---|---|---|---|
| 5.1 | [Hardening con CIS](#) | TOOL | P | 🔜 |
| 5.2 | [Seguridad de K8s](#) | OSS | I | 🔜 |
| 5.3 | [Auditoría de AWS](#) | LAB | I | 🔜 |
| 5.4 | [Identidad y PKI](#) | LAB | I | 🔜 |
| 5.5 | [Lo que el DNS cifrado no oculta](dns-blocking/) | LAB+DETECT | P | 🚧 |

### 6. Gobernanza, riesgo y privacidad
| # | Proyecto | Tipo | Origen | Estado |
|---|---|---|---|---|
| 6.1 | [Riesgos del homelab](#) | REPORT | P | 🔜 |
| 6.2 | [Gap analysis ISO 27001](#) | REPORT | P | 🔜 |
| 6.3 | [DPIA + BCP](#) | REPORT | P | 🔜 |
| 6.4 | [Compliance-as-Code](#) | TOOL | P+I | 🔜 |

## 🤝 Contribuciones open source

| Proyecto | Contribución | Estado |
|---|---|---|
| | | |

## 🎓 Certificaciones y formación

| Certificación | Estado |
|---|---|
| | |

---

📍 Plan completo: [ROADMAP.md](ROADMAP.md) · Estructura y criterios de repos: [docs/estructura-repos.md](docs/estructura-repos.md) · Plantillas: [templates/](templates/)
