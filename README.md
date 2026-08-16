# صفحه‌ی پخش ویدیو

یک صفحه‌ی ساده که ویدیو رو داخل مرورگر پخش می‌کنه. لینکش رو به هر کسی بدی، باز می‌کنه و تماشا می‌کنه — بدون دانلود اجباری، بدون اکانت.

**ویدیو داخل ریپو نمیره.** به عنوان GitHub Release آپلود میشه (سقف ۲ گیگ برای هر فایل)، و این صفحه ازش استریم می‌کنه.

---

## مرحله ۰ — نصب ffmpeg (فقط یک بار)

```bash
winget install Gyan.FFmpeg
```

بعد از نصب، ترمینال رو ببند و یکی جدید باز کن تا PATH به‌روز بشه.

## مرحله ۱ — فشرده کردن ویدیو

سقف هر فایل در Release دو گیگابایته، پس ویدیوی ۸ گیگی باید کوچیک بشه:

```bash
.\compress.ps1 -Source "C:\path\to\video.mp4"
```

خروجی `output.mp4` ساخته میشه. اگر بازم بالای ۲ گیگ بود، اسکریپت خودش دستور فشرده‌تر رو بهت پیشنهاد میده (مثلاً `-Crf 26` یا `-MaxHeight 720`).

## مرحله ۲ — ساخت ریپو و پوش

```bash
git init -b main; git add .; git commit -m "video player page"
```

```bash
gh repo create my-video --public --source=. --push
```

## مرحله ۳ — آپلود ویدیو به Release

```bash
gh release create v1 output.mp4 --title "Video" --notes ""
```

آپلود ۲ گیگ بسته به سرعت اینترنت طول می‌کشه. بعدش لینک مستقیم فایل این شکلیه:

```
https://github.com/<username>/my-video/releases/download/v1/output.mp4
```

## مرحله ۴ — فعال کردن GitHub Pages

```bash
gh api -X POST repos/{owner}/my-video/pages -f "source[branch]=main" -f "source[path]=/"
```

(اگر خطا داد، از سایت: repo → Settings → Pages → Source: `main` / `root`)

## مرحله ۵ — گذاشتن لینک داخل config.js

فایل `config.js` رو باز کن، `url` رو برابر لینک مرحله‌ی ۳ بذار، بعد:

```bash
git add config.js; git commit -m "set video url"; git push
```

یکی دو دقیقه بعد صفحه بالا میاد.

---

## لینک نهایی

```
https://<username>.github.io/my-video/
```

همین رو به طرف بده.

---

## ویدیوی بعدی؟

فقط دو تا کار:

```bash
.\compress.ps1 -Source "C:\path\to\new-video.mp4"; gh release create v2 output.mp4 --title "Video 2"
```

بعد `url` داخل `config.js` رو به `v2` تغییر بده و پوش کن.

---

## تست محلی قبل از پوش (اختیاری)

```bash
python -m http.server 8777
```

بعد `http://localhost:8777` رو توی مرورگر باز کن. (باز کردن مستقیم `index.html` با دابل‌کلیک کار نمی‌کنه چون مرورگر جلوی لود شدن `config.js` از روی `file://` رو می‌گیره.)

---

## نکته‌ها

- **`-movflags +faststart`** توی اسکریپت فشرده‌سازی حیاتیه. بدون این، مرورگر باید کل فایل رو دانلود کنه تا پخش شروع بشه.
- **ریپو باید public باشه**، وگرنه لینک Release برای طرف مقابل باز نمیشه.
- **لینک محرمانه نیست.** هر کسی لینک رو داشته باشه می‌تونه ببینه. برای محتوای خصوصی جای مناسبی نیست.
- استفاده از گیت‌هاب به عنوان CDN ویدیو در شرایط استفاده‌ی گیت‌هاب منطقه‌ی خاکستریه. برای یکی دو ویدیوی شخصی مشکلی پیش نمیاد؛ برای ترافیک سنگین یا کانال دائمی، جای درستی نیست.
