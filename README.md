# Claude Awake

A macOS menu-bar sun that keeps your Mac working with the lid closed, but only while an AI app you chose (Claude, ChatGPT or Codex) is actually working, and only for as long as you choose.
Everything else sleeps normally, and sleep comes back on its own on low battery or a thermal warning.

Pull the string down from the sun to pick how long:

![Pulling the string from the sun to 2 hours](docs/pull.png)

Or click it for the menu:

![The Claude Awake menu](docs/menu.png)

> The menu is in Hebrew. A translation of every item is in [The menu](#the-menu) below.

## Requirements

- macOS 13 (Ventura) or later. The app is built with `LSMinimumSystemVersion 13.0` and uses `SMAppService` for "open at login", which needs macOS 13.
- Apple Silicon or Intel. The release is a universal binary.
- An administrator account. The installer asks for your password once.
- To build from source: Xcode Command Line Tools (`xcode-select --install`).

## Install

### Option A: download the release

1. Download `Claude-Awake-v2.0.0.zip` from the [latest release](https://github.com/elyagol/claude-awake/releases/latest) and unzip it.
2. Move `Claude Awake.app` to `/Applications`.
3. The app is **unsigned** (ad-hoc signed, not notarized by Apple), so macOS will block it the first time. Pick one:
   - **Terminal, one line (simplest):**
     ```bash
     xattr -dr com.apple.quarantine "/Applications/Claude Awake.app"
     ```
     Then open the app normally.
   - **macOS 13 and 14:** right-click the app, choose **Open**, then **Open** again.
   - **macOS 15 and later:** open the app once, close the warning, then go to **System Settings > Privacy & Security**, scroll down and click **Open Anyway**.

   If you used one of the last two options and the installer window is blocked later, run the Terminal line above. It clears the flag for the scripts inside the app too.
4. A moon or warning icon appears in the menu bar. Click it and choose **התקן** ("Install"). A Terminal window opens and asks for your Mac password once.

### Option B: build from source

No Gatekeeper warning, since you built it yourself.

```bash
git clone https://github.com/elyagol/claude-awake.git
cd claude-awake
./app/build.sh
open "Claude Awake.app"
```

Then click the menu-bar icon and choose **התקן** ("Install"). You can move the built app to `/Applications` afterwards; the install and uninstall scripts are copied inside the app.

## How it works

1. **The signal.** When Claude, ChatGPT or Codex is doing work, it holds a macOS sleep assertion (`NoIdleSleepAssertion`, `PreventUserIdleSystemSleep` or `PreventSystemSleep`). You can see these yourself with `pmset -g assertions`.
2. **The watcher.** A small shell script (`watch.sh`) runs as a root LaunchDaemon (`com.elyagol.claude-lid-awake`). Every 10 seconds it checks whether an app you switched on holds one of those assertions.
3. **The switch.** Normally a closed lid sends a Mac to sleep no matter what. While the condition holds, the watcher runs `pmset -a disablesleep 1`, which keeps the Mac awake with the lid closed. When the work ends, it runs `pmset -a disablesleep 0` and the Mac sleeps normally again.
4. **The timer.** Each flag file holds an expiry (Unix seconds, or `inf` for no limit). The watcher treats an expired flag as off, so the window ends even if the menu-bar app is not running. The Mac is still held awake only while the chosen AI is working inside that window.
5. **The menu-bar app** only writes small flag files in `~/Library/Application Support/ClaudeLidAwake/` (`claude`, `gpt`). It never runs anything as root itself.

**Why it asks for your password once:** `pmset disablesleep` can only be changed by root. The installer puts the watcher in `/usr/local/libexec/` and registers it in `/Library/LaunchDaemons/`, and both need administrator rights. After that, switching on and off needs no password.

## Safety rules

The watcher lets the Mac sleep again, even while an AI app is working, when:

- the Mac is on battery and the charge is **below 20%**, or
- macOS reports **any thermal warning** (`pmset -g therm`).

When the watcher is stopped or uninstalled it always sets `disablesleep` back to `0`.

## The menu

| Hebrew | English |
|---|---|
| כבוי - המחשב נרדם כרגיל | Off: the Mac sleeps normally |
| דלוק עד ... - ער רק כש-... עובד | On until ...: awake only while ... is working |
| Claude / GPT (ChatGPT, Codex) | The two switches: which AI apps count |
| ער עד... (רק כל עוד ה-AI עובד) | Awake until... (only while the AI is working) |
| 15 דק׳ ... 4 שעות, ∞, כבוי | The durations. Choosing one applies it right away. ∞ = no time limit, כבוי = off |
| התקן (פעם אחת, מבקש סיסמה) | Install (once, asks for your password) |
| עדכן כדי להפעיל את הטיימר ואת GPT (מבקש סיסמה פעם אחת) | Update to enable the timer and GPT (asks for your password once) |
| פתח אוטומטית בהפעלת המחשב | Open at login |
| הצג זמן שנותר בסרגל | Show time left in the menu bar |
| הצג רמז | Show the hint again |
| סגור את הווידג'ט | Quit the widget |

**Using it:** press the icon and drag down to pull the string. Each notch is a duration (15, 20, 25, 30, 45 minutes, 1, 2, 3, 4 hours, then ∞); let go to choose it. The sun gets its caffeine on the way down: a coffee at 1 hour, a big fountain cup at 2, an energy drink at 3, and at ∞ a line it snorts. Drag back up to cancel, or press Esc. A plain click, a right-click or a Control-click opens the menu. A click never switches anything on or off by itself.

**The time limit** is a window on the clock, starting when you let go. Inside it the Mac is held awake only while the chosen AI is working; when it ends, everything turns off.

**Updating from v1:** the timer and the GPT switch need the newer watcher. If the menu shows **עדכן כדי להפעיל את הטיימר ואת GPT** ("Update to enable the timer and GPT"), click it once; a Terminal window asks for your password one time. A fresh install already has it.

**Icons:** moon = off. Sun with closed eyes = on, waiting. Sun with open eyes = an AI app is working and the Mac is being kept awake. The rays burn down as the time runs out. Warning triangle = not installed yet.

## Uninstall

Run `uninstall.command`: double-click it in this repo, or find it inside the app (right-click `Claude Awake.app` > Show Package Contents > Contents > Resources). It asks for your password once. It removes the LaunchDaemon and the watcher script, and restores normal sleep (`pmset -a disablesleep 0`). Then quit the app and delete `Claude Awake.app`.

To remove the switch files too:

```bash
rm -rf ~/Library/Application\ Support/ClaudeLidAwake
```

## Disclaimer

Running with the lid closed means less airflow, and a Mac kept awake inside a bag or a closed sleeve can get hot. Use it on a desk or another open, hard surface. The tool lets the Mac sleep on a thermal warning, but it cannot see how the Mac is being carried. Use at your own risk; see [LICENSE](LICENSE).

Not affiliated with Anthropic or OpenAI. Claude, ChatGPT and Codex are trademarks of their owners.

---

## בעברית

שמש בשורת התפריטים של המק, שמשאירה את המחשב עובד עם מכסה סגור, רק כל עוד אפליקציית AI שבחרת (Claude, ChatGPT או Codex) באמת עובדת, ורק לזמן שבחרת.
כל השאר נרדם כרגיל, והשינה חוזרת לבד כשהסוללה נמוכה או כשהמחשב מתחמם.

**דרישות:** macOS 13 ומעלה, Apple Silicon או Intel, וחשבון מנהל (הסיסמה נדרשת פעם אחת).

**התקנה מהגרסה המוכנה:**

1. מורידים את `Claude-Awake-v2.0.0.zip` מ[דף הגרסאות](https://github.com/elyagol/claude-awake/releases/latest) ופותחים.
2. מעבירים את `Claude Awake.app` לתיקיית Applications.
3. האפליקציה לא חתומה אצל Apple, ולכן macOS יחסום אותה בפעם הראשונה. הדרך הפשוטה: להריץ בטרמינל את השורה הבאה, ואז לפתוח כרגיל:
   ```bash
   xattr -dr com.apple.quarantine "/Applications/Claude Awake.app"
   ```
   אפשר גם: ב-macOS 13 ו-14, קליק ימני על האפליקציה ואז "פתח". ב-macOS 15 ומעלה, הגדרות המערכת > פרטיות ואבטחה > "פתח בכל זאת".
4. לוחצים על האייקון בשורת התפריטים ובוחרים "התקן". נפתח חלון טרמינל שמבקש את סיסמת המק פעם אחת.

**התקנה מקוד המקור:** `./app/build.sh` ואז `open "Claude Awake.app"`, בלי אזהרת אבטחה.

**איך זה עובד:** כש-Claude או ChatGPT עובדים, הם מחזיקים "נעילת שינה" של macOS. סקריפט קטן רץ כשירות מערכת (LaunchDaemon) ובודק כל 10 שניות אם אפליקציה שהדלקת מחזיקה נעילה כזו. אם כן, הוא מריץ `pmset -a disablesleep 1` והמחשב נשאר ער גם עם מכסה סגור. כשהעבודה נגמרת, הוא מחזיר את השינה הרגילה. הסיסמה נדרשת פעם אחת כי רק מנהל מערכת יכול לשנות את ההגדרה הזו.

**כללי בטיחות:** המחשב חוזר להירדם, גם באמצע עבודה, כשהוא על סוללה מתחת ל-20%, או כש-macOS מדווח על אזהרת חום.

**שימוש:** לוחצים על השמש וגוררים למטה כדי למשוך את החוט. כל שנתה היא משך זמן (15, 20, 25, 30, 45 דקות, 1, 2, 3, 4 שעות, ואז ∞), ועוזבים כדי לבחור. בדרך השמש מקבלת קפאין: קפה בשעה, כוס שתייה גדולה בשעתיים, משקה אנרגיה בשלוש, וב-∞ שורה שהיא מסניפה. גרירה חזרה למעלה או Esc מבטלים. לחיצה רגילה או קליק ימני פותחים את התפריט, ושם אפשר גם לבחור זמן או "כבוי". לחיצה לא מדליקה ולא מכבה כלום בעצמה.

**הטיימר:** "עד X" הוא חלון זמן לפי השעון, מהרגע שעוזבים את החוט. בתוכו המחשב נשאר ער רק כל עוד ה-AI שבחרת עובד, ובסוף החלון הכול נכבה. בתפריט: מתגים ל-Claude ול-GPT, כפתורי זמן שחלים מיד, ו"כבוי" ליד ה-∞.

**סמלים:** ירח = כבוי. שמש עם עיניים עצומות = דלוק, ממתין. שמש עם עיניים פקוחות = AI עובד והמחשב ער. הקרניים נשרפות ככל שהזמן אוזל.

**עדכון מגרסה 1:** הטיימר ומתג ה-GPT צריכים את השירות החדש. אם בתפריט מופיע "עדכן כדי להפעיל את הטיימר ואת GPT", לוחצים עליו פעם אחת, וחלון טרמינל מבקש את הסיסמה פעם אחת. בהתקנה חדשה זה כבר בפנים.

**הסרה:** מריצים את `uninstall.command` (לחיצה כפולה עליו בתיקייה של הקוד, או בתוך האפליקציה: קליק ימני על `Claude Awake.app` > הצג את תוכן החבילה > Contents > Resources). הוא מבקש סיסמה פעם אחת, מוחק את השירות ומחזיר שינה רגילה.

**הסתייגות:** מחשב ער עם מכסה סגור בתוך תיק עלול להתחמם. השתמשו בו על משטח פתוח וקשיח. השימוש באחריותכם.

## License

[MIT](LICENSE) © 2026 Elyagol Studio
