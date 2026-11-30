# TiltGuard

**A MetaTrader 5 Expert Advisor that stops you from revenge trading.**
*EA สำหรับ MT5 ที่กันไม่ให้คุณเทรดตามอารมณ์* — [ภาษาไทยด้านล่าง](#ภาษาไทย)

<p>
  <img src="docs/panel-unlocked.png" width="400" alt="TiltGuard panel - trading allowed">
  <img src="docs/panel-locked.png" width="400" alt="TiltGuard panel - locked">
</p>

---

## English

Lost two trades in a row and want to win it back right now? TiltGuard locks your account until the next trading day. While locked, any position you open, from desktop or phone, is closed immediately.

### Features

- **N consecutive losses** → locked until the next day (default 2)
- **Daily loss over X%** of start-of-day balance → locked until the next day (default 3%)
- **Lot limit, your choice of mode** for EURUSD, GBPUSD, XAUUSD and other symbols (broker suffixes like `EURUSDz` or `XAUUSD.m` are supported):
  - **Fixed max lot** per order
  - **Lot per 1,000 of balance**: grows and shrinks with your account (uses start-of-day balance)
  - **Risk % per trade**: Stop Loss required within a grace period; trades risking more than your limit are closed
- **No lot increase after a loss**: the next trade can't be bigger than the losing one
- **Pending orders** placed while locked are deleted
- **Hard to cheat**: restarting MT5, re-attaching the EA, or loosening the inputs doesn't unlock it
- **On-chart status panel** in English or Thai
- **Reset button** for testing, shown only on demo accounts

### Install

**Easiest:** download `TiltGuard.ex5` from the [latest release](../../releases/latest), put it in `MQL5/Experts/` (MT5: **File → Open Data Folder**), restart MT5 or right-click **Expert Advisors → Refresh** in Navigator, then continue from step 4.

**From source:**

1. Download `TiltGuard.mq5` from this repo
2. In MT5: **File → Open Data Folder**, put the file in `MQL5/Experts/`
3. Press **F4** (MetaEditor), open the file, press **F7** to compile (`0 errors`)
4. In **Navigator → Expert Advisors**, drag **TiltGuard** onto **one** chart. It watches the whole account.
   - Use a chart of a symbol your broker actually has, e.g. `EURUSDz` rather than `EURUSD` if your broker adds a suffix
5. Tick **Allow Algo Trading**, set the rules in **Inputs**
6. Make sure the **Algo Trading** toolbar button is green

> ⚠️ Always try it on a **demo account** first.

### Settings

| Input | Default | Meaning |
|---|---|---|
| Max consecutive losses | 2 | Losses in a row before locking (0 = off) |
| Max daily loss % | 3.0 | Daily loss as % of start-of-day balance before locking (0 = off) |
| No lot increase after loss | true | Next trade can't be bigger than the losing one |
| Reset hour | 0 | Hour the new trading day starts (broker server time) |
| Lot limit mode | Fixed max lot | `Fixed max lot`, `Lot per 1,000 of balance`, or `Risk % per trade` |
| *Fixed:* Max lot EURUSD / GBPUSD / XAUUSD / Other | 0.10 / 0.10 / 0.05 / 0.10 | Max lot per order (0 = no limit) |
| *Per balance:* Lot per 1,000 EURUSD / GBPUSD / XAUUSD / Other | 0.01 / 0.01 / 0.005 / 0.01 | Lot allowed per 1,000 of start-of-day balance, rounded down (never below the broker's minimum lot) |
| *Risk:* Max risk per trade % | 1.0 | Loss at Stop Loss as % of start-of-day balance |
| *Risk:* SL grace seconds | 30 | Time to set a Stop Loss after opening; no SL by then → closed |
| Language | English | Panel and alert language (English / Thai) |

Defaults are placeholders. Set the numbers that match your own trading plan.

**Risk mode notes:** a position is closed if its Stop Loss is removed or moved so the risk goes above the limit. Positions opened before you switched to risk mode are not checked.

### Testing on a demo account

Set `Max consecutive losses` = 1 to test quickly.

| Test | Expected |
|---|---|
| Open a small trade and close it at a loss | Panel shows "LOCKED until ..." |
| Open a trade while locked (desktop or phone) | Closed immediately + alert |
| Open a lot above the limit | Closed immediately |
| Re-attach the EA / loosen inputs while locked | Still locked |
| Click "Reset lock (demo only)" | Trading allowed again, counting restarts |

### Limitations

- Removing the EA or turning off **Algo Trading** disables it (the panel warns when Algo Trading is off)
- MT5 must stay running on a PC or VPS. Trades opened from the mobile app are still closed while it runs
- Positions opened before installing the EA aren't closed by the lot rules
- Designed for **hedging** accounts; netting accounts are partially supported
- Partial closes count as separate wins/losses
- Each blocked trade costs a small spread

---

## ภาษาไทย

แพ้ติดกัน 2 ไม้แล้วหัวร้อน อยากกดเอาคืน? TiltGuard จะล็อกบัญชีให้จนถึงวันใหม่ ถ้าคุณกดเปิดออเดอร์ตอนล็อกอยู่ ไม่ว่าจะกดจากคอมหรือจากมือถือ EA จะปิดออเดอร์นั้นทันที

### ทำอะไรได้บ้าง

- **แพ้ติดกันครบ N ไม้** → ล็อกถึงวันใหม่ (ค่าเริ่มต้น 2 ไม้)
- **ขาดทุนวันนี้เกิน X%** → ล็อกถึงวันใหม่ (ค่าเริ่มต้น 3%)
- **จำกัด lot เลือกได้ 3 แบบ** แยกตามคู่เงิน EURUSD, GBPUSD, XAUUSD และคู่อื่นๆ (รองรับชื่อที่มีตัวต่อท้าย เช่น `EURUSDz`, `XAUUSD.m`)
  - **lot คงที่** ต่อออเดอร์
  - **lot ต่อทุก 1,000 ของยอดเงิน** เพิ่มหรือลดตามพอร์ต (คิดจากยอดเงินต้นวัน)
  - **ความเสี่ยง % ต่อไม้** ต้องตั้ง Stop Loss ภายในเวลาที่กำหนด ถ้าเสี่ยงเกินกำหนด ออเดอร์จะถูกปิด
- **ห้ามเพิ่ม lot หลังแพ้** ไม้ถัดไปต้องไม่ใหญ่กว่าไม้ที่เพิ่งแพ้
- **ลบ pending order** ที่ตั้งระหว่างล็อก
- **กันโกงตัวเอง** ปิดเปิด MT5 ใหม่ ถอดแล้วใส่ EA ใหม่ หรือแก้ค่ากฎให้หลวมขึ้น ล็อกก็ยังอยู่จนถึงวันใหม่
- **กล่องสถานะบนกราฟ** เลือกได้ทั้งภาษาอังกฤษและไทย
- **ปุ่มล้างล็อก** ใช้ทดสอบซ้ำได้ มีเฉพาะในบัญชี Demo

<img src="docs/alert-blocked.png" width="420" alt="แจ้งเตือนเมื่อออเดอร์ถูกปิด">

### ติดตั้ง

**ง่ายที่สุด:** โหลด `TiltGuard.ex5` จาก [Release ล่าสุด](../../releases/latest) วางไว้ใน `MQL5/Experts/` (ใน MT5 ไปที่ **File → Open Data Folder**) แล้วปิดเปิด MT5 ใหม่ หรือคลิกขวาที่ **Expert Advisors → Refresh** ใน Navigator จากนั้นทำต่อตั้งแต่ข้อ 4

**จากซอร์สโค้ด:**

1. ดาวน์โหลด `TiltGuard.mq5` จาก repo นี้
2. ใน MT5 ไปที่ **File → Open Data Folder** แล้ววางไฟล์ไว้ใน `MQL5/Experts/`
3. กด **F4** เพื่อเปิด MetaEditor → เปิด `TiltGuard.mq5` → กด **F7** (Compile) ต้องขึ้น `0 errors`
4. กลับไปที่ MT5 → **Navigator → Expert Advisors** → ลาก **TiltGuard** ไปวางบนกราฟไหนก็ได้ **1 กราฟ** (EA คุมทั้งบัญชี)
   - ต้องเป็นกราฟของคู่เงินที่มีข้อมูลจริง เช่น ถ้าโบรกเกอร์ใช้ `EURUSDz` ให้เปิดกราฟ `EURUSDz` ไม่ใช่ `EURUSD`
5. ติ๊ก **Allow Algo Trading** แล้วตั้งกฎในแท็บ Inputs
   - **อยากให้แสดงเป็นภาษาไทย:** ตั้ง `Language` เป็น **ภาษาไทย** (ค่าเริ่มต้นเป็นภาษาอังกฤษ)
6. เปิดปุ่ม **Algo Trading** บนแถบเครื่องมือให้เป็นสีเขียว

> ⚠️ ลองใน **บัญชี Demo** ก่อนใช้กับเงินจริงเสมอ

### การตั้งค่า

| ค่า | ค่าเริ่มต้น | ความหมาย |
|---|---|---|
| Max consecutive losses | 2 | แพ้ติดกันกี่ไม้แล้วล็อก (0 = ปิด) |
| Max daily loss % | 3.0 | ขาดทุนวันนี้กี่ % ของยอดเงินต้นวันแล้วล็อก (0 = ปิด) |
| No lot increase after loss | true | ห้ามเปิด lot ใหญ่กว่าไม้ที่เพิ่งแพ้ |
| Reset hour | 0 | วันใหม่เริ่มกี่โมง (เวลาเซิร์ฟเวอร์โบรกเกอร์) |
| Lot limit mode | Fixed max lot | `Fixed max lot` (lot คงที่), `Lot per 1,000 of balance` (ตามยอดเงิน) หรือ `Risk % per trade` (ตามความเสี่ยง) |
| *Fixed:* Max lot EURUSD / GBPUSD / XAUUSD / Other | 0.10 / 0.10 / 0.05 / 0.10 | lot สูงสุดต่อออเดอร์ (0 = ไม่จำกัด) |
| *Per balance:* Lot per 1,000 EURUSD / GBPUSD / XAUUSD / Other | 0.01 / 0.01 / 0.005 / 0.01 | lot ต่อทุก 1,000 ของยอดเงินต้นวัน ปัดลง (ไม่ต่ำกว่า lot ขั้นต่ำของโบรกเกอร์) |
| *Risk:* Max risk per trade % | 1.0 | ขาดทุนที่ Stop Loss คิดเป็นกี่ % ของยอดเงินต้นวัน |
| *Risk:* SL grace seconds | 30 | เวลาให้ตั้ง Stop Loss หลังเปิดออเดอร์ ถ้าไม่ตั้ง ออเดอร์จะถูกปิด |
| Language | English | ภาษาบนกล่องสถานะและแจ้งเตือน (อังกฤษ / ไทย) |

ค่าเริ่มต้นเป็นแค่ตัวอย่าง ให้ตั้งตัวเลขตามแผนเทรดของคุณเอง

**หมายเหตุโหมด Risk:** ถ้าลบ Stop Loss ออก หรือเลื่อน SL จนความเสี่ยงเกินกำหนด ออเดอร์จะถูกปิด ส่วนออเดอร์ที่เปิดไว้ก่อนเปลี่ยนมาใช้โหมดนี้จะไม่ถูกเช็ก

### ทดสอบใน Demo

ตั้ง `Max consecutive losses` = 1 เพื่อให้ทดสอบเร็ว

| ทดสอบ | สิ่งที่ควรเกิด |
|---|---|
| เปิดออเดอร์เล็กๆ แล้วปิดตอนขาดทุน | กล่องขึ้น "ล็อก ถึง ..." |
| เปิดออเดอร์ตอนล็อกอยู่ (จากคอมหรือมือถือ) | ถูกปิดทันที + มีแจ้งเตือน |
| เปิด lot เกินที่ตั้งไว้ | ถูกปิดทันที |
| ถอดแล้วใส่ EA ใหม่ / แก้ค่ากฎตอนล็อก | ยังล็อกอยู่ |
| กดปุ่ม "ล้างล็อก (เฉพาะ Demo)" | กลับมาเทรดได้ นับใหม่ |

### ข้อจำกัด

- ถ้า**ถอด EA ออก**หรือ**ปิดปุ่ม Algo Trading** ระบบจะหยุดทำงาน (กล่องสถานะจะเตือนเมื่อ Algo Trading ปิดอยู่)
- MT5 ต้องเปิดค้างไว้ในคอมหรือ VPS ถ้าเทรดจากมือถือ EA ยังปิดออเดอร์ให้ได้ ตราบใดที่ MT5 บนคอมยังเปิดอยู่
- ออเดอร์ที่เปิดก่อนติดตั้ง EA จะไม่ถูกปิดด้วยกฎ lot
- ออกแบบมาสำหรับบัญชี **Hedging** ส่วนบัญชี Netting รองรับแค่บางส่วน
- ปิดออเดอร์บางส่วน (partial close) นับเป็นผลแพ้/ชนะแยกกัน
- ทุกครั้งที่ EA ปิดออเดอร์ที่ฝ่ากฎ คุณจะเสียค่าสเปรดเล็กน้อย

---

## Disclaimer

TiltGuard is a discipline tool, not trading advice. It does not predict markets or recommend trades. Use at your own risk; test on a demo account first.

TiltGuard เป็นเครื่องมือช่วยคุมวินัย ไม่ใช่คำแนะนำการลงทุน ไม่ได้บอกว่าควรซื้อหรือขายอะไร ผู้ใช้รับความเสี่ยงเอง และควรทดสอบใน Demo ก่อนใช้จริง

## License

[MIT](LICENSE)
