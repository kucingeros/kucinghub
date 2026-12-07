# KucingHub — Fish It

Script hub Roblox untuk game **Fish It**, ditulis dari nol. Bukan copy LimeHub — fitur mirip, UI beda total ("Sunset Glass": sidebar kiri vertikal, gradien indigo ke amber, tanpa library UI eksternal).

## Cara pakai

Di executor (Delta / Fluxus / dsb), jalankan:

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/kucingeros/kucinghub/main/fishit.lua"))()
```

Atau copy-paste isi `fishit.lua` langsung ke executor.

- `RightShift` — sembunyikan / tampilkan UI
- Berhenti darurat: `getgenv().KUCING_STOP = true`

## Fitur (v1.1)

- **Farm:** Auto Fish Legit / Cepat, Auto Totem, Auto Enchant, Anti-AFK, Auto Favorite, Auto Index, Auto Quest (Pirate + Crystal)
- **Treasure:** Treasure Hunt Runner (deteksi Sunken Wreckage, pakai Oxygen Tank, klaim chest, balik ke posisi semula), Treasure Server Hopper, Auto UFO, Auto Orb, Veilshard Miner, Auto Buy Merchant, Daily Locker
- **Trade:** Trade By Tokens / Rarity / Name ke target, Auto-Accept trade masuk (hanya dari target kalau diisi)
- **Jual & Craft:** Auto Sell, Jual Semua, beli bait/rod, craft charm, Transcended Stone, beli Weather Event
- **Teleport:** ke Merchant / Altar / Spawn (dicari dari nama di map), ke pemain, server hop, rejoin
- **Pemain:** WalkSpeed, FPS Boost, statistik sesi
- **Webhook:** Discord opsional untuk tangkapan (URL diisi sendiri, bisa sembunyikan nama)
- **Config:** tersimpan lokal (`kucinghub_fishit.json` kalau executor mendukung `writefile`)
- Tanpa key system, tanpa HWID.

## Peringatan

Script ini melanggar ToS Roblox dan bisa berujung **ban akun**. Pakai akun cadangan, dengan risiko sendiri. Remote game dicari berdasarkan nama, jadi kalau game update dan nama remote berubah, sebagian fitur bisa berhenti jalan sampai script diperbarui.

## Lisensi

MIT — lihat `LICENSE`.
