# Mocklet Self-Hosted License

> **DRAFT for owner review — not in effect.** Items marked `[TO CONFIRM]` need a decision
> from the licensor before the first public release. This draft is not legal advice; have it
> checked by a lawyer in the licensor's jurisdiction.

Version 1.0 draft, December 2026

This license applies to the Mocklet server software distributed as the container images
`mocklet-server` (and any later `mocklet-*` server images), including the bundled web UI,
in object code form (the **Software**). It does **not** apply to the files in the
`mocklet-self-hosted` repository (Helm chart, Docker Compose files, Nomad jobs, examples and
guides), which are licensed under the Apache License 2.0, nor to the Mocklet CLI, MCP server
and integrations, which carry their own licenses.

The Software is licensed by [TO CONFIRM: licensor legal name and address] (**Licensor**, "we").
The **Licensee** ("you") is the organization on whose behalf the Software is downloaded,
installed or used, or the individual if they use it for themselves. By downloading,
installing or using the Software, the person doing so confirms that they have authority to
accept this license for that organization. If you do not agree, or have no such authority,
do not use the Software.

## 1. License grant

Subject to this license, Licensor grants you a free of charge, non-exclusive,
non-transferable (except as permitted in section 11.4), non-sublicensable, worldwide license to:

1. install and run any number of copies of the Software on infrastructure that you own or
   control, or that a hosting provider operates on your behalf;
2. use the Software for the internal purposes of your organization, including development,
   testing and continuous integration of your own and your clients' software;
3. make copies of the Software as needed for the uses above, including backups and internal
   container registry mirrors;
4. build derived container images for your internal use that add files or settings on top of
   the Software (for example, corporate CA certificates, configuration or monitoring agents)
   without changing the Software's own files;
5. redistribute unmodified official images of the Software, together with this license, for
   example to a partner who runs Mocklet for its own internal purposes; each recipient is
   licensed directly by Licensor under this license.

Your employees, and contractors or hosting providers acting solely on your behalf and under
your direction, may install, operate and use the Software for you, and you may give them
copies for that purpose. They get no rights of their own to use the Software or to offer it
to others. You are responsible for their compliance with this license.

## 2. Restrictions

You may not:

1. sell, rent, lease or sublicense the Software;
2. provide the Software, or functionality substantially derived from it, to third parties
   as a hosted or managed service (for example, offering mock servers based on the Software
   to customers who are not part of your organization);
3. distribute modified copies of the Software, or derived images built under section 1.4,
   outside your organization (except to contractors and hosting providers acting for you);
4. modify, patch or adapt the Software's own files (binaries, web UI assets, bundled
   notices), except as described in section 1.4 and through documented settings,
   environment variables and files;
5. reverse engineer, decompile or disassemble the Software, except to the extent that
   applicable law expressly permits this despite this restriction;
6. remove or alter any license, copyright or other proprietary notices, including the
   third-party notices shipped with the Software;
7. circumvent any technical limitation of the Software, or use it in violation of applicable law.

## 3. Third-party components

The Software includes third-party open source components. They are licensed to you under
their own licenses, listed in the file `THIRD_PARTY_LICENSES` inside the image
(`/app/THIRD_PARTY_LICENSES`). Where such a license grants you rights that conflict with this
license, that license prevails for that component. Source code of components whose license
requires it (for example, files under the Mozilla Public License 2.0) is available from the
locations listed in that file.

## 4. Data and telemetry

By default the Software checks for new releases once a day; this request carries the
Software version and install method but no installation identifier. Telemetry, which
includes a random installation identifier and installation statistics, is sent only if an
administrator turns it on. What is sent and how to turn each of these off is described at
[TO CONFIRM: https://mocklet.io/docs/self-host/telemetry]. Apart from that, the Software
does not send data you process with it to Licensor. You are responsible for meeting the
data protection obligations that apply to the data you process with the Software.

## 5. Ownership and feedback

The Software is licensed, not sold. Licensor and its licensors keep all rights, title and
interest in the Software, including intellectual property rights. All rights not expressly
granted are reserved. If you send us suggestions or feedback, we may use them without
obligation to you.

## 6. Updates and future versions

Licensor may release new versions under this license or under different terms, including
paid editions. A version you have already received remains licensed to you under the terms
it was released with. Licensor has no obligation to provide updates, support or maintenance.

## 7. No warranty

THE SOFTWARE IS PROVIDED "AS IS" AND "AS AVAILABLE", WITHOUT WARRANTY OF ANY KIND, EXPRESS
OR IMPLIED, INCLUDING WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE, TITLE
AND NON-INFRINGEMENT, TO THE MAXIMUM EXTENT PERMITTED BY APPLICABLE LAW. You are responsible
for operating, securing and backing up your installation and your data.

## 8. Limitation of liability

TO THE MAXIMUM EXTENT PERMITTED BY APPLICABLE LAW, LICENSOR WILL NOT BE LIABLE FOR ANY
INDIRECT, INCIDENTAL, SPECIAL, CONSEQUENTIAL OR PUNITIVE DAMAGES, OR FOR LOSS OF DATA,
PROFITS, REVENUE OR BUSINESS, ARISING OUT OF OR RELATED TO THE SOFTWARE OR THIS LICENSE,
EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGES. LICENSOR'S TOTAL LIABILITY UNDER THIS
LICENSE IS LIMITED TO [TO CONFIRM: 100 USD / EUR]. Nothing in this license limits liability
that cannot be limited under applicable law.

## 9. Termination

This license ends automatically if you breach it and do not cure the breach within 30 days
after you become aware of it. When it ends, you must stop using the Software and delete all
copies. Sections 3, 5, 7, 8, 9 and 11 survive termination.

## 10. Export control

You will comply with the export control and sanctions laws that apply to your use of the
Software.

## 11. General

1. This license is governed by the laws of [TO CONFIRM: jurisdiction], without regard to
   its conflict of laws rules. The courts of [TO CONFIRM: venue] have exclusive jurisdiction,
   except where applicable consumer protection law provides otherwise.
2. If any provision is held unenforceable, it will be enforced to the maximum extent
   permissible and the remaining provisions stay in effect.
3. This license is the entire agreement between you and Licensor about the Software and
   supersedes any prior agreement on the same subject. A separate signed agreement with
   Licensor (for example, for a paid edition) prevails over this license where they differ.
4. You may not assign this license without Licensor's written consent, except to a successor
   of your whole business. Licensor may assign it.

Questions about this license: [TO CONFIRM: legal@mocklet.io or another existing mailbox].
