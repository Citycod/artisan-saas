# Artisan Quote: plumber test guide

Use **Artisan Quote v8** for this test. Download the signed Android APK:
https://github.com/Citycod/artisanpage/releases/download/v0.1.0-build8/app-release.apk

Use the fictional customer **Mr Test**. Do not enter a real customer's phone number, address or private details while testing. The website's Download button still points to v6; use the v8 link above. If an earlier signed version is installed, install v8 over it without uninstalling so your saved app data stays available.

## 1. Open the app and sign in

1. Open Artisan Quote. After the brief splash, a returning user should see **Welcome back**, an email field, a **4-digit PIN** field and **Sign in**. The story screens should not replay.
2. Enter the email and PIN you used before. A returning user should not need a new email code each time.
3. Check that Home shows your saved business name and the Talk, Snap, Type and Screenshot actions.
4. If you cannot remember your PIN, use **Forgot PIN?**. Do not send the reset link or PIN to anyone.

If you see **Create your account** instead of **Welcome back**, take a screenshot and report it. The v8 APK still has the older, confusing registration-link wording under the sign-in form; that wording has been corrected in source for a later update.

## 2. Fixed-price plumbing quotation: ₦5,000,000

Tap **Type** and paste the text below. You can also tap the Talk circle and speak the same words naturally. Use a *new* draft for the voice test so you can compare the results.

> Prepare a quotation for Mr Test. The job is complete plumbing work for his newly built three-bedroom apartment. The agreed lump-sum price for the plumbing work is five million naira. I have not given an item-by-item breakdown.

Check these points:

- The customer is **Mr Test**. The job is plumbing for a newly built three-bedroom apartment.
- The amount is **₦5,000,000**. The app does not add materials, transport or workmanship prices that you did not state.
- A request for an item breakdown may appear under **Suggestions**. It must not block confirmation of a complete lump-sum quote.
- If the app asks for missing information, answer it once. It should move forward rather than repeat the same question. Use **Fill am myself** if it cannot understand the answer.
- On **Check am well**, tap any incorrect line to edit it. Confirm only when the customer, job and total are correct.
- Tap **E correct** once. The success screen should show a quote number and **View and share quote**. It must not create a second quote if tapped twice.
- Open the quote. Check its PDF quotation and that it contains only saved facts. The PDF should show ₦5,000,000 and the amount in words.

## 3. Open-cheque plumbing request: price not yet agreed

Start another new draft and speak or paste:

> Prepare a quotation for Mr Test for complete plumbing work in his newly built three-bedroom apartment. The client says it is an open cheque. We have not agreed on a price yet. Do not put any price in the quote.

Check these points:

- The app must **not invent a price** or treat “open cheque” as a naira amount.
- It should ask for the missing price. **E correct** must stay unavailable while the price is unknown.
- Try answering by voice, then try typing an amount **only if you want to complete this test quote**: “The agreed price for the complete plumbing work is five million naira.” The question should clear and the total should become ₦5,000,000.
- If an answer is not understood, the app should keep the typed words or voice note for retry and offer **Fill am myself**. It should not make you start the entire quote again.

## 4. Check correction and mismatch handling

For a separate test draft, paste this deliberately conflicting example:

> Prepare a quotation for Mr Test. Plumbing installation is four million naira. Workmanship is one million naira. The total is four million naira.

The calculated total is **₦5,000,000**, but the stated total is **₦4,000,000**. The app should show both numbers and offer **Use calculated total** or **Fix a price**. It must not silently change either price. Choose the correct option for this fictional test, then review the final total before confirming.

## 5. Test photos and retry

Write a fictional note on paper: “Mr Test; complete plumbing installation for a three-bedroom apartment; ₦5,000,000 lump sum.” Use **Snap** to photograph it, or use **Screenshot** to choose an image from the phone. Check that the extracted facts match the note. If an upload fails, tap **Try again**; the image should still be available.

To test the voice retry, record a short job description, stop, tap **Hear am**, and then **Send am**. If an upload fails, the recording should remain available for retry. You can also tap **Talk again** before sending. If microphone permission is refused, the previous saved recording should remain available.

## 6. Test saved quotes, revision and sharing

1. On Home, check that the confirmed quote appears under recent quotes. **See all** should open **My quotes**.
2. Open the quote. Check the customer, total, items and version history. Create a test revision by text or voice, for example: “Change the plumbing work price to four million five hundred thousand naira.” Review old versus new before confirming. The older version should remain in history.
3. Tap **Make an invoice**. The invoice PDF should use the confirmed saved data and show the correct total.
4. Tap **Send on WhatsApp**. The Android share sheet should offer the PDF. Only choose **Yes, mark sent** after you actually share it. If you cancel sharing, choose **Not yet**; the quote should not be marked Sent.
5. If available, share a fictional audio note or image *into* Artisan Quote from WhatsApp or the phone's share menu. It should open the existing capture flow, including when Artisan Quote was closed.
6. Open **View uploaded inputs** from the quote. Check that saved source media can be reviewed or deleted as expected.

## 7. What to report

For every problem, note the **screen title**, **what you tapped or said**, **what appeared**, and **what you expected**. A screenshot helps; keep real customer details and PINs out of it. In particular, report any repeated question, wrong amount, missing word from a voice note, failed PDF share, or screen that cannot move forward.

This is a tester checklist, not a claim that every real-phone flow has passed. The phone checks above are the remaining validation before the public landing-page download is changed from v6 to v8.
