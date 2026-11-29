# BUU Portal Auto-Login

สคริปต์สำหรับล็อกอิน Captive Portal ของมหาวิทยาลัยบูรพา (`https://authen.buu.ac.th:1003`) อัตโนมัติบน Windows แบบพกพา (Portable) ไม่ต้องติดตั้งโปรแกรมเพิ่มเติม

## ไฟล์ในโปรเจกต์

- `1_SETUP_autologin.cmd` — ตั้งค่าบัญชี BUU, เข้ารหัสข้อมูล, และลงทะเบียน Task ให้ล็อกอินอัตโนมัติ
- `2_LOGIN_now.cmd` — ตรวจสอบสถานะอินเทอร์เน็ตและล็อกอินทันทีแบบแสดงผลทางหน้าจอ
- `3_REMOVE_autologin.cmd` — ลบข้อมูลบัญชีที่บันทึกไว้และถอด Task อัตโนมัติออก
- `buu_autologin.ps1` — สคริปต์ PowerShell หลักที่ทำงานเบื้องหลัง

## วิธีใช้งาน

### 1. ตั้งค่าครั้งแรก
1. ดาวน์โหลดหรือ Clone โปรเจกต์นี้ลงในเครื่อง Windows
2. ดับเบิลคลิกไฟล์ `1_SETUP_autologin.cmd`
3. กรอก **BUU Username** และ **BUU Password**
4. สคริปต์จะบันทึกข้อมูลแบบเข้ารหัสด้วย Windows DPAPI ลงใน `portal_cred.xml` (ถอดรหัสได้เฉพาะผู้ใช้และเครื่องนั้นเท่านั้น) และสร้าง Scheduled Task ชื่อ `BUU-Portal-AutoLogin` เพื่อทำงานอัตโนมัติเมื่อ:
   - เข้าสู่ระบบ Windows (Logon)
   - เชื่อมต่อเครือข่าย / Wi-Fi ใหม่ (`Microsoft-Windows-NetworkProfile/Operational` Event ID `10000` หน่วง 3 วินาทีหลังเชื่อมต่อ)
   - ทุก ๆ 5 นาที (สำรองกรณีเชื่อมต่อค้างหรือหลุดระหว่างใช้งาน)

> **หมายเหตุ:** หากสร้าง Scheduled Task ไม่สำเร็จ ยังสามารถใช้งานการล็อกอินด้วยตนเองผ่าน `2_LOGIN_now.cmd` ได้ตลอดเวลา

### 2. ล็อกอินทันทีด้วยตนเอง
- รันไฟล์ `2_LOGIN_now.cmd` เพื่อตรวจสอบการเชื่อมต่อและสั่งล็อกอินทันทีพร้อมแสดงสถานะบนหน้าจอ

### 3. ยกเลิกการใช้งาน / ลบข้อมูลบัญชี
- รันไฟล์ `3_REMOVE_autologin.cmd` เพื่อลบ Task `BUU-Portal-AutoLogin` รวมถึงไฟล์ `portal_cred.xml` และ `portal_bad_cred.flag`

## พารามิเตอร์ของ `buu_autologin.ps1`

สามารถเรียกใช้ PowerShell สคริปต์โดยตรงพร้อมสวิตช์ต่าง ๆ ได้:

```powershell
# ตั้งค่าบัญชีและ Scheduled Task แล้วทดสอบล็อกอินทันที
.\buu_autologin.ps1 -Setup

# ตรวจสอบและล็อกอินครั้งเดียวพร้อมแสดงสถานะ
.\buu_autologin.ps1 -Interactive

# วนตรวจจับและล็อกอินทุก ๆ 60 วินาทีในหน้าต่างปัจจุบัน
.\buu_autologin.ps1 -Loop

# ลบข้อมูลที่บันทึกไว้และถอด Scheduled Task
.\buu_autologin.ps1 -Remove
```

## การทำงานและความปลอดภัย

- **ตรวจสอบสถานะอินเทอร์เน็ต:** ทดสอบเชื่อมต่อ `http://www.msftconnecttest.com/connecttest.txt` ก่อน ถ้าออนไลน์อยู่แล้วจะไม่ส่งคำขอล็อกอินซ้ำ
- **ป้องกันบัญชีถูกล็อก:** หากพบรหัสผ่านผิดหรือการล็อกอินถูกปฏิเสธ สคริปต์จะสร้างไฟล์ `portal_bad_cred.flag` เพื่อหยุดการล็อกอินอัตโนมัติชั่วคราว จนกว่าจะรัน `1_SETUP_autologin.cmd` ใหม่อีกครั้ง
- **บันทึกการทำงาน (Log):** บันทึกลงไฟล์ `portal_autologin.log` (รีเซ็ตอัตโนมัติเมื่อขนาดไฟล์เกิน 128 KB)
- **ไฟล์ที่สร้างขณะใช้งาน:** `portal_cred.xml`, `portal_bad_cred.flag` และ `portal_autologin.log` ถูกระบุไว้ใน `.gitignore` แล้ว เพื่อป้องกันการเผลอ commit ข้อมูลส่วนตัวขึ้น Git
