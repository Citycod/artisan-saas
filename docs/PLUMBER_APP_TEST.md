# Artisan Quote: plumber test guide

These are **fictional test prices**, not a real plumbing estimate or market price list. Use the made-up customer **Mr Test**. Do not enter a real customer's private details while testing.

For emulator voice testing, start `launch-emulator.ps1` so the emulator can receive your laptop microphone. Install the latest signed APK from `app/build/app/outputs/flutter-apk/app-release.apk` on your Android phone. The public landing-page APK may be older; check its build number before using this test guide.

## 1. Sign in

Open the app. Returning users should see **Welcome back**, email, **4-digit PIN**, and **Sign in**. Enter your existing email and PIN. The three story screens should only appear on first launch. Your saved business name should appear on Home. If the backend says it cannot connect while saving a new PIN, check that Render has deployed the current backend: the older hosted build lacked the PIN endpoint. Do not share your PIN or email code.

## 2. Scenario 1: standard plumbing option, exactly ₦5,000,000

**Job:** Complete plumbing installation for Mr Test's newly built three-bedroom apartment. These quantities and specifications are invented solely to test extraction and arithmetic.

| Material or charge | Quantity | Unit price | Line total |
| --- | ---: | ---: | ---: |
| 20 mm PPR water pipe | 20 lengths | ₦25,000 | ₦500,000 |
| 25 mm PPR water pipe | 12 lengths | ₦35,000 | ₦420,000 |
| PPR elbows, tees and couplers | 1 lot | ₦280,000 | ₦280,000 |
| 110 mm PVC soil pipe | 10 lengths | ₦30,000 | ₦300,000 |
| 50 mm PVC waste pipe | 10 lengths | ₦15,000 | ₦150,000 |
| PVC waste and soil fittings | 1 lot | ₦100,000 | ₦100,000 |
| Toilet WC sets | 3 sets | ₦200,000 | ₦600,000 |
| Wash hand basins | 3 units | ₦100,000 | ₦300,000 |
| Shower mixers | 3 units | ₦80,000 | ₦240,000 |
| Kitchen sink | 1 unit | ₦120,000 | ₦120,000 |
| Taps and isolation valves | 1 lot | ₦450,000 | ₦450,000 |
| Water tank and pump | 1 lot | ₦800,000 | ₦800,000 |
| **Materials subtotal** | | | **₦4,260,000** |
| Workmanship | 1 job | ₦650,000 | ₦650,000 |
| Transport | 1 job | ₦90,000 | ₦90,000 |
| **Total** | | | **₦5,000,000** |

### Text to paste into Type

Paste the whole block below. The app should make **12 material lines**, plus separate workmanship and transport charges. It should calculate line totals itself from the quantities and unit prices.

> Prepare a quotation for Mr Test. Project: complete plumbing installation for a newly built three-bedroom apartment. Twenty lengths of 20 mm PPR water pipe at 25,000 naira per length. Twelve lengths of 25 mm PPR water pipe at 35,000 naira per length. One lot of PPR elbows, tees and couplers at 280,000 naira. Ten lengths of 110 mm PVC soil pipe at 30,000 naira per length. Ten lengths of 50 mm PVC waste pipe at 15,000 naira per length. One lot of PVC waste and soil fittings at 100,000 naira. Three toilet WC sets at 200,000 naira each. Three wash hand basins at 100,000 naira each. Three shower mixers at 80,000 naira each. One kitchen sink at 120,000 naira. One lot of taps and isolation valves at 450,000 naira. One water tank and pump set at 800,000 naira. Workmanship is 650,000 naira. Transport is 90,000 naira. The agreed total is five million naira.

### Voice test

Start a **new draft**, tap the Talk circle and read the same text at a comfortable pace. Stop, tap **Hear am** to check your recording, then **Send am**. Compare the extracted items and amounts with the table. If the app misses a line, note exactly which one; correct it before confirming.

## 3. Scenario 2: open cheque means no spending cap, quoted at ₦8,000,000

Here “open cheque” means the client has **no fixed spending cap**. It does **not** mean that the quotation has no prices. This fictional higher-spec option has an itemized quoted price and a calculated total.

| Material or charge | Quantity | Unit price | Line total |
| --- | ---: | ---: | ---: |
| 20 mm PPR water pipe | 20 lengths | ₦35,000 | ₦700,000 |
| 25 mm PPR water pipe | 12 lengths | ₦50,000 | ₦600,000 |
| PPR elbows, tees and couplers | 1 lot | ₦400,000 | ₦400,000 |
| 110 mm PVC soil pipe | 10 lengths | ₦40,000 | ₦400,000 |
| 50 mm PVC waste pipe | 10 lengths | ₦22,000 | ₦220,000 |
| PVC waste and soil fittings | 1 lot | ₦180,000 | ₦180,000 |
| Toilet WC sets | 3 sets | ₦350,000 | ₦1,050,000 |
| Wash hand basins | 3 units | ₦180,000 | ₦540,000 |
| Shower mixers | 3 units | ₦150,000 | ₦450,000 |
| Kitchen sink | 1 unit | ₦250,000 | ₦250,000 |
| Taps and isolation valves | 1 lot | ₦650,000 | ₦650,000 |
| Water tank and pump | 1 lot | ₦1,200,000 | ₦1,200,000 |
| **Materials subtotal** | | | **₦6,640,000** |
| Workmanship | 1 job | ₦1,100,000 | ₦1,100,000 |
| Transport | 1 job | ₦260,000 | ₦260,000 |
| **Total** | | | **₦8,000,000** |

### Text to paste into Type

> Prepare a quotation for Mr Test for complete plumbing installation in his newly built three-bedroom apartment. The client has no fixed spending cap, but this quoted option has exact prices. Twenty lengths of 20 mm PPR water pipe at 35,000 naira per length. Twelve lengths of 25 mm PPR water pipe at 50,000 naira per length. One lot of PPR elbows, tees and couplers at 400,000 naira. Ten lengths of 110 mm PVC soil pipe at 40,000 naira per length. Ten lengths of 50 mm PVC waste pipe at 22,000 naira per length. One lot of PVC waste and soil fittings at 180,000 naira. Three toilet WC sets at 350,000 naira each. Three wash hand basins at 180,000 naira each. Three shower mixers at 150,000 naira each. One kitchen sink at 250,000 naira. One lot of taps and isolation valves at 650,000 naira. One water tank and pump set at 1,200,000 naira. Workmanship is 1,100,000 naira. Transport is 260,000 naira. The quoted total is eight million naira.

Repeat this as a **separate voice draft** if you want to compare speech with text. The app should show the **₦8,000,000** total and must not treat “open cheque” as an extra charge.

## 4. Check, correct and confirm each quote

For each scenario, compare all 12 material lines against its table. Check quantity, unit price, calculated line total, workmanship, transport, customer name and final total. Tap an incorrect line on **Check am well** to fix it. The app should never silently invent a missing price.

If the app asks a question, answer it once and verify that the question clears. Use **Fill am myself** when the voice or text answer cannot be mapped. Tap **E correct** only after every figure is right. The success screen should show one quote number and **View and share quote**.

To test a mismatch separately, enter: “Plumbing installation is four million naira. Workmanship is one million naira. The total is four million naira.” The calculated total is **₦5,000,000**. The app should show both totals and offer **Use calculated total** or **Fix a price**. It should not change any price without your choice.

## 5. PDF, revision, invoice and sharing

1. Open **View and share quote** after confirmation. The PDF should contain the saved customer, material lines, separate charges, total and amount in words. Scenario 1 must total ₦5,000,000; scenario 2 must total ₦8,000,000.
2. On Home, find the quote in recent quotes. **See all** should open **My quotes**.
3. Revise one quote by voice or text: “Change the kitchen sink unit price to 130,000 naira.” Review the old and new amounts before confirming. The old version must remain in version history; the new total should increase by **₦10,000** for scenario 1.
4. Tap **Make an invoice** and check its PDF against the confirmed quote version.
5. Tap **Send on WhatsApp**. Only choose **Yes, mark sent** if you actually shared the PDF. If you cancel, choose **Not yet**.
6. Test **Snap** with a handwritten fictional price list and **Screenshot** with a fictional saved image. On a failed upload, **Try again** should keep the original input.
7. If available, share a fictional image or voice note into Artisan Quote from WhatsApp while the app is closed. It should open the capture flow. Check **View uploaded inputs** for retained source files.

## 6. Report problems

For each problem, send the screen title, what you typed or said, what the app displayed, and what you expected. A screenshot helps. Never include a real customer's details, your PIN or an email code.

This guide tests the app; it does not claim that all real-phone flows have passed. The public landing-page download remains on v6 until v8 passes a real-phone check.
