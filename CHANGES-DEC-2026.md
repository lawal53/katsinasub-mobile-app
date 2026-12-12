# KATSINASUB - everything added since the Nov 27 version

- Customers never see provider web addresses (messages, receipts, chatbot, API, app).
- Admin: rename network types; move plans between types; Profit Finder (day / month / year) in Reports.
- Admin: Transaction Lookup (ask the provider, provider callback inbox), Support Tickets, Support hours setting.
- cron-maintenance.php (ONE cron, every 5 minutes): stuck orders, low provider balance e-mail, daily database backup, daily error e-mail.
- Receipts (website + app): new design, exact airtime amount, plan / exam name on top, real Recipient and Sender names with masked phone, no balance box, QR to verify (verify-receipt.php), download image, Buy again.
- Transfer: new screen (recipient box, Recents, Favourites, quick amounts up to 20,000), history opens the receipt, receipt after transfer fixed.
- Amount boxes show thousands commas.
- Registration: valid Nigerian phone only; no links in name or username.
- Exam pin: no phone number field or receipt line.
- Contact page + support tickets (website, admin, app).
- App: 5-minute lock fixed; statement download as PDF or CSV, download or share.
- Add to home screen manifest for the website.
- config.php is UNCHANGED from your original.

Website: nothing to run, tables create themselves. App: run  flutter pub get  (new packages: qr_flutter, pdf, file_saver).

## Security round (Dec 10)
- legitdataway-webhook.php REMOVED (and its Settings card and Security-page warning). Delete the file on the server and remove the callback URL in the Legitdataway dashboard.
- Daily backup now goes to a folder OUTSIDE the website (katsinasub-backups, next to public_html) with an unguessable file name.
- includes/ and flutter-app-starter/ are blocked from the web. Extra file types blocked in .htaccess.
- Data receipts (website and app) no longer show the Amount line. The QR check page still shows it.
- Admin NIN/BVN Verifications page rebuilt: stats cards, filters (period, type, status, method, slip, search), pages of 50, full details page per verification (customer, money, everything the provider returned, photo), CSV download. Opening a detail page and exporting are recorded in the Audit Log. Numbers are partly hidden in the list.
- NIN and BVN now have their OWN provider settings (Admin > Settings). Until you save them, both keep using the provider that was set before.
- The "Information" slip type is removed from NIN (old records still show). NIN slips: Regular, Standard, Premium.
- "Generate PDF" for NIN and BVN (website and app): the PDF is built by our server in KATSINASUB's own format (3 layouts for NIN, 1 for BVN), downloadable to the phone or shareable. Includes a link anyone can use to check it is genuine (shows type, status, date and a partly hidden name only). The old "Official PDF from provider" button is hidden unless setting identity_official_slip = 1.
- New library files: includes/fpdf.php and includes/font/ (FPDF, free to use).

## Round 3 (Dec 12)
- NIN/BVN receipts: History opens the receipt, the receipt shows EVERYTHING the provider returned (and the photo) and has Download PDF. The Information slip has no PDF: customers see all the details on the receipt.
- Verification needs the consent box (website and app); the tick is saved (time, address, website or app) and shown to the admin on the verification page.
- Money warning pop-up before every NIN/BVN verification, following the admin settings (charge kept or full refund). Fixed: a failure charge of 0 now really means 0.
- Admin: Service Switches (lock any part: data, airtime, cable, electricity, exam pins, card printing, NIN, NIN by phone, BVN, airtime to cash, transfer; and airtime network by network). Locked parts are hidden on the website and in the app and refused by the server.
- Admin: Settings > NIN/BVN PDF and slips (PDF on/off, which slips are on, what the PDF shows, notice text, sample PDFs) and Information slip price.
- One email, one username and one phone number per account (registration and admin edit).
- My Details page (website and app): name, username, phone, email.
- NIN and BVN each have their own provider (Admin > Settings).
