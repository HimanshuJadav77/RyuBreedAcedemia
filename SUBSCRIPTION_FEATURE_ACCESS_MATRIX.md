# RyuBreed Academia — Subscription Feature Access Matrix

This document defines the authoritative feature entitlements, capacity limits, trial policies, and expiration behavior for RyuBreed Academia.

---

## 1. Plan Overview

| Plan Tier | Price (INR) | Validity | Student Limit | Batch Limit | Staff Limit | Description |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **Free (Local Only)** | ₹0 | Unlimited | 25 | 2 | 1 | Basic local offline database only. No cloud sync, no multi-device, no advanced academics. |
| **7-Day Free Trial** | ₹0 | 7 Days (one per institute) | Unlimited | Unlimited | Unlimited | Full Smart tier experience for new institutes. Backend enforced. |
| **Core** | ₹99 | 30 Days | 150 | 10 | 5 | Starter cloud synchronization, multi-device backup, fee structures & PDF receipts. |
| **Smart** | ₹199 | 30 Days | Unlimited | Unlimited | Unlimited | Full institutional intelligence hub: homework, tests, merit certificates, and automated analytics. |

---

## 2. Detailed Feature Matrix

| Feature / Capability | Free (Local) | 7-Day Trial | Core (₹99) | Smart (₹199) |
| :--- | :---: | :---: | :---: | :---: |
| **Local SQLite Database** | ✅ | ✅ | ✅ | ✅ |
| **Local Offline Read Access** | ✅ | ✅ | ✅ | ✅ |
| **Cloud Synchronization** | ❌ | ✅ | ✅ | ✅ |
| **Multi-Device Sync** | ❌ | ✅ | ✅ | ✅ |
| **Batch Fee Structures** | ❌ | ✅ | ✅ | ✅ |
| **Custom PDF Fee Receipts** | ❌ | ✅ | ✅ | ✅ |
| **Homework & Submissions** | ❌ | ✅ | ❌ | ✅ |
| **Tests & Medal Rank Lists** | ❌ | ✅ | ❌ | ✅ |
| **Study Material Library** | ❌ | ✅ | ❌ | ✅ |
| **Chapters & Lesson Plans** | ❌ | ✅ | ❌ | ✅ |
| **Automated WhatsApp Reports** | ❌ | ✅ | ❌ | ✅ |
| **Institute Performance Reports (PDF)** | ❌ | ✅ | ❌ | ✅ |
| **Student ID Card Generator** | ❌ | ✅ | ❌ | ✅ |
| **Academic Merit Certificates** | ❌ | ✅ | ❌ | ✅ |

---

## 3. Expiration Policy & Safety Guarantees

When a trial or paid subscription expires:
1. **Zero Data Loss Guarantee**: Local SQLite student records, batches, attendance history, and fee ledgers are **NEVER deleted** upon subscription expiration.
2. **Safe Read-Only State**: Users can view all existing offline records.
3. **Graceful Action Guards**: When a user attempts to add new students beyond quota or access Smart modules (like creating a test or exporting PDF reports), the `SubscriptionGuardModal` is displayed prompting them to renew or upgrade.
4. **Authoritative Expiry Verification**: Expiration is calculated in UTC against authoritative server time, preventing client device clock manipulation from bypassing expiry checks.

