# PharmaPOS Native (Android + Windows PC)

Native offline-first Flutter POS app built with **local SQLite** (`sqflite` on Android, `sqflite_common_ffi` on Windows) that automatically syncs back to your PharmaPOS PHP/MySQL server whenever internet returns.

## Features
- **100% Native** (Flutter + Material 3 — NOT a WebView wrapper)
- **Offline SQLite Database**: Medicines catalog, pending sales queue, cold-chain temperature logs
- **Auto Sync Engine**: Monitors connectivity (`connectivity_plus`) and syncs automatically when back online + every 60 seconds + manual **Sync Now**
- **Idempotent Sales Sync**: Every sale gets a unique `client_uuid` so it is never double-billed on the server
- **Full POS Flow**: Fast search, unit/strip/box picker dialog, `LOW`/`OUT` badges, discount (`Rs`/`%`), `Exact` cash button, payment method selector, offline stock deduction
- **Cold-Chain Logging**: Log fridge/room temperatures offline and sync to `/api/temperature`
- **Offline Demo Mode**: Test immediately on Android or Windows without connecting a server

## Automated Builds
GitHub Actions compiles both platforms automatically:
- **Android:** `PharmaPOS-Android.apk`
- **Windows PC:** `PharmaPOS-Windows-x64.zip` (extract and run `pharmapos_native.exe`)
