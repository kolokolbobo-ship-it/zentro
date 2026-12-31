# 1.8.0 the final fragment

**Большое обновление: своя лента коротких видео, подборка на дорогу и поиск по словам из видео.** И Zentro теперь есть для Arch Linux.

## Что нового

- **Скорость, таймер сна, удержание.** У каждого канала своя скорость. Таймер плавно убавляет звук и ставит паузу. Удерживайте палец на видео, и оно пойдёт вдвое быстрее.
- **Очередь.** «Смотреть следующим» и «В конец очереди», порядок меняется перетаскиванием. Работает и в фоне.
- **Коллекции.** Обложки, сортировка, «Смотреть всё» и «Скачать всё».
- **Обзор.** Темы и каналы, которых вы ещё не смотрели. У каждого видео написано, почему оно здесь.
- **Zentro Vertical.** Лента вертикальных видео до трёх минут: свайп, колёсико или стрелки. Никаких счётчиков. Можно попросить напомнить о перерыве или выключить ленту совсем.
- **В дорогу.** Скажите, сколько вам ехать, и Zentro соберёт видео на это время с точностью до минуты и с учётом вашей скорости.
- **Тоннель.** Заранее скачивает следующие видео из очереди и удаляет просмотренные. Связь пропала, а очередь идёт дальше. Включается в настройках.
- **Поиск по фразе.** Введите слова, и видео откроется на нужной секунде: в открытом видео или во всём, что вы смотрели и сохранили.
- **Arch Linux.** Отдельная сборка, подходит и для EndeavourOS.
- **Перенос из YouTube в Linux.** Браузер для входа вы выбираете сами.

Всё это работает на вашем устройстве: без аккаунта, сервера и слежки.

## Что стоит знать

- Поиск по фразе работает там, где у видео есть субтитры, автоматические тоже подходят.
- Лента Vertical и комментарии приходят с YouTube. Если он что-то изменит, они могут временно пропасть.
- «Тоннель» по умолчанию выключен и качает только по Wi-Fi.
- Видео с возрастным ограничением не поддерживаются.

## Перед обновлением

Сделайте копию: «Настройки» → «Экспорт резервной копии». Библиотека перейдёт в новую версию сама.

## Какой файл выбрать

- **Windows:** этой версии для Windows нет, последняя для неё [1.5.0](https://github.com/kolokolbobo-ship-it/zentro/releases/tag/v1.5.0).
- **Android 10 и новее:** `Zentro-1.8.0.apk`.
- **Arch Linux, EndeavourOS:** `zentro-bin-1.8.0-1-x86_64.pkg.tar.zst`, установка командой `sudo pacman -U`. Без установки: `Zentro-1.8.0-linux-x64.tar.gz`.

Контрольные суммы лежат в `SHA256SUMS.txt`.

---

# In English

**A big update: a feed of short upright videos, videos picked for your trip, and search by the words said in a video.** Zentro also runs on Arch Linux now.

## What is new

- **Speed, sleep timer, hold.** Every channel keeps its own speed. The timer fades the sound and pauses. Hold a finger on the picture to go twice as fast.
- **Queue.** Play next or last, drag to reorder. It goes on in the background.
- **Collections.** Covers, sorting, play all and download all.
- **Overview.** Topics and channels you have not watched yet, each with the reason why it is there.
- **Zentro Vertical.** Upright videos of up to three minutes: swipe, wheel or arrow keys. No counters. It can remind you to take a break, or be turned off completely.
- **For the road.** Say how long you travel, and Zentro picks videos for that time to the minute, at the speed you watch.
- **Tunnel.** Downloads the next videos of the queue ahead and deletes the watched ones. The connection goes, the queue goes on. Turn it on in Settings.
- **Search by phrase.** Type words, and the video opens at that second: in the open video, or in everything you watched and saved.
- **Arch Linux.** A build of its own, good for EndeavourOS too.
- **YouTube import on Linux.** You choose the browser to sign in with.

All of it happens on your device: no account, no server, no tracking.

## Good to know

- Search by phrase needs subtitles; automatic ones are fine.
- Vertical and its comments come from YouTube and may be gone for a while if it changes something.
- Tunnel is off by default and uses Wi-Fi only.
- Age-restricted videos are not supported.

## Before you update

Make a copy: Settings → Export backup. Your library moves to the new version by itself.

## Which file to take

- **Arch Linux, EndeavourOS:** `zentro-bin-1.8.0-1-x86_64.pkg.tar.zst`, install it with `sudo pacman -U`. Without installing: `Zentro-1.8.0-linux-x64.tar.gz`.
- **Android 10 or newer:** `Zentro-1.8.0.apk`.
- **Windows:** this version is not made for Windows; the last one is [1.5.0](https://github.com/kolokolbobo-ship-it/zentro/releases/tag/v1.5.0).

The checksums are in `SHA256SUMS.txt`.
