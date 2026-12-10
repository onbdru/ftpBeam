(() => {
	const REPO = 'onbdru/ftpBeam';
	const RELEASES_FALLBACK = `https://github.com/${REPO}/releases/latest`;
	const API_LATEST = `https://api.github.com/repos/${REPO}/releases/latest`;

	// --- 1. Dark-by-default theme switcher in footer ---
	const metaScheme = document.querySelector('meta[name="color-scheme"]');
	const metaThemeColor = document.querySelector('meta[name="theme-color"]');
	const themeButtons = Array.from(document.querySelectorAll('[data-set-theme]'));

	function applyTheme(theme) {
		const normalized = theme === 'light' ? 'light' : 'dark';
		document.documentElement.dataset.theme = normalized;
		if (metaScheme) metaScheme.content = normalized;
		if (metaThemeColor) {
			metaThemeColor.content = normalized === 'light' ? '#f6f8fc' : '#111215';
		}
		for (const btn of themeButtons) {
			const isMatch = btn.getAttribute('data-set-theme') === normalized;
			btn.setAttribute('aria-pressed', String(isMatch));
		}
	}

	const savedTheme = (() => {
		try { return localStorage.getItem('theme'); } catch { return null; }
	})();
	applyTheme(savedTheme === 'light' ? 'light' : 'dark');

	for (const btn of themeButtons) {
		btn.addEventListener('click', () => {
			const next = btn.getAttribute('data-set-theme') === 'light' ? 'light' : 'dark';
			try { localStorage.setItem('theme', next); } catch { /* ignore */ }
			applyTheme(next);
		});
	}

	window.addEventListener('storage', (event) => {
		if (event.key === 'theme') {
			applyTheme(event.newValue === 'light' ? 'light' : 'dark');
		}
	});

	// --- 2. Accessible Copy Button (Invoker Commands + fallback) ---
	const timers = new WeakMap();
	let lastAnnouncement = '';

	function reportCopy(button, ok) {
		const tip = button.nextElementSibling;
		clearTimeout(timers.get(button));
		button.removeAttribute('data-copied');
		button.removeAttribute('data-failed');

		const lang = document.documentElement.lang === 'ru' ? 'ru' : 'en';
		let message = ok
			? (lang === 'ru' ? 'Скопировано' : 'Copied')
			: (lang === 'ru' ? 'Ошибка копирования' : 'Copy failed');

		if (message === lastAnnouncement) {
			message += '\u00A0';
		}
		lastAnnouncement = message;

		if (tip) tip.textContent = '';
		void button.offsetWidth;
		button.setAttribute(ok ? 'data-copied' : 'data-failed', '');
		requestAnimationFrame(() => {
			if (tip) tip.textContent = message;
		});

		timers.set(button, setTimeout(() => {
			button.removeAttribute('data-copied');
			button.removeAttribute('data-failed');
			if (tip) tip.textContent = '';
		}, 2000));
	}

	async function copyFromTarget(button, target) {
		if (!target) return;
		const text = target.matches('input, textarea')
			? target.value
			: target.innerText.trim();
		if (!text) return;
		try {
			await navigator.clipboard.writeText(text);
			reportCopy(button, true);
		} catch {
			reportCopy(button, false);
		}
	}

	document.addEventListener('command', (event) => {
		if (event.command?.startsWith('--copy')) {
			copyFromTarget(event.source, event.target);
		}
	}, true);

	if (!('CommandEvent' in window)) {
		document.addEventListener('click', (event) => {
			if (event.defaultPrevented) return;
			const button = event.target.closest('button[command^="--copy"]');
			if (!button) return;
			const target = document.getElementById(button.getAttribute('commandfor'));
			if (target) copyFromTarget(button, target);
		});
	}

	// --- 3. EN / RU Localization ---
	const translations = {
		en: {
			'nav.features': 'Features',
			'nav.quickstart': 'Quick Start',
			'nav.shortcuts': 'Shortcuts',
			'nav.download': 'Download',
			'hero.badge': 'macOS 14.0+ · Apple Silicon (arm64) · Open Source',
			'hero.titleLead': 'Fast, native',
			'hero.titleAccent': 'FTP & SFTP',
			'hero.titleTail': 'for macOS.',
			'hero.subtitle': 'A lightweight dual-pane file manager built in pure Swift. Citadel SFTP, libcurl FTP/FTPS, grouped transfer queue, live editor auto-upload, and macOS Keychain — with zero Electron bloat.',
			'hero.download': 'Download for macOS',
			'hero.github': 'View on GitHub',
			'm.1.title': '100% Native Swift',
			'm.1.sub': 'SwiftUI + AppKit, zero Electron',
			'm.2.title': 'SFTP · FTP · FTPS',
			'm.2.sub': 'Citadel & libcurl engines',
			'm.3.title': 'Dual-Pane & Finder',
			'm.3.sub': 'Server ↔ Server & Drag & Drop',
			'm.4.title': 'macOS Keychain',
			'm.4.sub': 'TOFU host verification',
			'features.kicker': 'Architecture & Workflow',
			'features.title': 'Built for speed and clarity',
			'features.sub': 'Everything you need for daily server work without cloud lock-in or visual noise.',
			'f1.title': 'SFTP, FTP & FTPS',
			'f1.desc': 'Connect via SFTP (password or SSH key + passphrase), plain FTP, or FTPS Explicit & Implicit TLS with automatic transient handshake recovery.',
			'f2.title': 'Independent Dual Panes',
			'f2.desc': 'Switch either pane between Bookmarks, Local FS, or Remote Server — including Server ↔ Server transfers and Finder drops.',
			'f3.title': 'TOFU Trust & Keychain',
			'f3.desc': 'Verify SSH host keys and self-signed TLS certificates on first connect. Secrets stay strictly in macOS Keychain.',
			'f4.title': 'Live External Editing',
			'f4.desc': 'Open remote files in VS Code, Sublime, or TextEdit. Saving with Cmd + S automatically uploads changes back via DispatchSource.',
			'f5.title': 'Grouped Queue, CHMOD & ZIP',
			'f5.desc': 'Folder-grouped transfer queue with per-file, per-group, and Stop All controls, conflict resolution, recursive CHMOD, and remote ZIP/Extract over SSH.',
			'f6.title': 'Manual WebDAV Sync',
			'f6.desc': 'Back up bookmarks to Yandex.Disk or any WebDAV server on demand with conflict resolution and JSON Export/Import.',
			'qs.kicker': 'Setup',
			'qs.title': 'First Launch (Gatekeeper)',
			'qs.sub': 'FTP Beam is free open-source software signed with an ad-hoc signature. After dragging FTP Beam.app into Applications, clear the quarantine flag once:',
			'qs.step1.title': 'Option 1 — Terminal (fastest)',
			'qs.step1.desc': 'Run this command once after moving the app to /Applications:',
			'qs.step2.title': 'Option 2 — System Settings',
			'qs.step2.desc': 'Try opening FTP Beam, then go to System Settings → Privacy & Security → Security and click Open Anyway.',
			'sc.kicker': 'Productivity',
			'sc.title': 'Keyboard Shortcuts',
			'sc.sub': 'Navigate and manage files without touching the mouse.',
			'sc.1': 'Refresh active pane',
			'sc.2': 'New folder',
			'sc.3': 'Toggle hidden files',
			'sc.4': 'Get Info / CHMOD',
			'sc.5': 'Copy full path',
			'sc.6': 'Quick filter',
			'sc.7': 'Delete selected',
			'sc.8': 'Open or rename',
			'sc.9': 'Preferences',
			'footer.left': 'FTP Beam · Native macOS FTP/SFTP client',
			'footer.releases': 'Releases',
			'footer.readme': 'Documentation',
			'theme.dark': 'Dark',
			'theme.light': 'Light'
		},
		ru: {
			'nav.features': 'Возможности',
			'nav.quickstart': 'Запуск',
			'nav.shortcuts': 'Клавиши',
			'nav.download': 'Скачать',
			'hero.badge': 'macOS 14.0+ · Apple Silicon (arm64) · Open Source',
			'hero.titleLead': 'Быстрый нативный',
			'hero.titleAccent': 'FTP и SFTP',
			'hero.titleTail': 'для macOS.',
			'hero.subtitle': 'Лёгкий двухпанельный файловый менеджер на чистом Swift. SFTP на базе Citadel, FTP/FTPS через libcurl, групповая очередь передач, автозагрузка из редактора и macOS Keychain — без Electron.',
			'hero.download': 'Скачать для macOS',
			'hero.github': 'Открыть GitHub',
			'm.1.title': 'Чистый Swift',
			'm.1.sub': 'SwiftUI + AppKit, без Electron',
			'm.2.title': 'SFTP · FTP · FTPS',
			'm.2.sub': 'Движки Citadel и libcurl',
			'm.3.title': '2 панели и Finder',
			'm.3.sub': 'Сервер ↔ Сервер и Drag & Drop',
			'm.4.title': 'macOS Keychain',
			'm.4.sub': 'TOFU-проверка хостов',
			'features.kicker': 'Архитектура и скорость',
			'features.title': 'Создан для скорости и порядка',
			'features.sub': 'Всё нужное для ежедневной работы с серверами без облачных привязок и лишнего шума.',
			'f1.title': 'SFTP, FTP и FTPS',
			'f1.desc': 'Подключение по SFTP (пароль или SSH-ключ с passphrase), FTP и FTPS (Explicit / Implicit TLS) с автоповтором при сбоях рукопожатия.',
			'f2.title': 'Независимые панели',
			'f2.desc': 'Любая панель переключается в Закладки, Локальную ФС или Сервер — включая передачу Сервер ↔ Сервер и перетягивание из Finder.',
			'f3.title': 'TOFU и macOS Keychain',
			'f3.desc': 'Проверка SSH-отпечатков и TLS-сертификатов при первом входе. Пароли хранятся только в системном Keychain.',
			'f4.title': 'Редактирование на лету',
			'f4.desc': 'Открывайте удалённые файлы в VS Code, Sublime или TextEdit — при сохранении (Cmd + S) файл сам улетает на сервер через DispatchSource.',
			'f5.title': 'Очередь по группам, CHMOD и ZIP',
			'f5.desc': 'Группировка передач по папкам с отменой отдельного файла, всей группы или всей очереди, окно конфликтов, рекурсивный CHMOD и ZIP по SSH.',
			'f6.title': 'Синхронизация WebDAV',
			'f6.desc': 'Ручная синхронизация закладок с Яндекс.Диском или любым WebDAV-сервером с выбором стороны конфликта + JSON.',
			'qs.kicker': 'Первый запуск',
			'qs.title': 'Обход Gatekeeper',
			'qs.sub': 'FTP Beam — бесплатный open-source проект с ad-hoc подписью. После переноса FTP Beam.app в Программы снимите карантин один раз:',
			'qs.step1.title': 'Способ 1 — Терминал (быстрее всего)',
			'qs.step1.desc': 'Выполните команду один раз после копирования приложения в /Applications:',
			'qs.step2.title': 'Способ 2 — Системные настройки',
			'qs.step2.desc': 'Попробуйте открыть FTP Beam, затем перейдите в Системные настройки → Конфиденциальность и безопасность → Всё равно открыть.',
			'sc.kicker': 'Управление',
			'sc.title': 'Горячие клавиши',
			'sc.sub': 'Быстрая работа с файлами без лишних кликов мышью.',
			'sc.1': 'Обновить панель',
			'sc.2': 'Новая папка',
			'sc.3': 'Скрытые файлы',
			'sc.4': 'Свойства / CHMOD',
			'sc.5': 'Копировать путь',
			'sc.6': 'Быстрый фильтр',
			'sc.7': 'Удалить выбранное',
			'sc.8': 'Открыть / переименовать',
			'sc.9': 'Настройки',
			'footer.left': 'FTP Beam · Нативный FTP/SFTP-клиент для macOS',
			'footer.releases': 'Релизы',
			'footer.readme': 'Документация',
			'theme.dark': 'Тёмная',
			'theme.light': 'Светлая'
		}
	};

	const langBtn = document.getElementById('lang-toggle');

	function applyLanguage(lang) {
		const dict = translations[lang] || translations.en;
		document.documentElement.lang = lang;
		for (const el of document.querySelectorAll('[data-i18n]')) {
			const key = el.getAttribute('data-i18n');
			if (dict[key]) {
				el.textContent = dict[key];
			}
		}
		if (langBtn) {
			langBtn.textContent = lang === 'ru' ? 'EN' : 'RU';
			langBtn.setAttribute(
				'aria-label',
				lang === 'ru' ? 'Switch language to English' : 'Переключить язык на русский'
			);
		}
	}

	const savedLang = (() => {
		try { return localStorage.getItem('lang'); } catch { return null; }
	})();
	const initialLang = savedLang === 'ru' || savedLang === 'en'
		? savedLang
		: (navigator.language?.toLowerCase().startsWith('ru') ? 'ru' : 'en');
	applyLanguage(initialLang);

	if (langBtn) {
		langBtn.addEventListener('click', () => {
			const next = document.documentElement.lang === 'ru' ? 'en' : 'ru';
			try { localStorage.setItem('lang', next); } catch { /* ignore */ }
			applyLanguage(next);
		});
	}

	// --- 4. Latest GitHub Release auto-link ---
	const downloadBtn = document.getElementById('download-btn');
	const navDownloadBtn = document.getElementById('nav-download-btn');

	async function loadLatestRelease() {
		if (!downloadBtn && !navDownloadBtn) return;
		try {
			const res = await fetch(API_LATEST, { headers: { Accept: 'application/vnd.github+json' } });
			if (!res.ok) return;
			const data = await res.json();
			const dmg = Array.isArray(data.assets)
				? data.assets.find((a) => a.name.endsWith('.dmg'))
				: null;
			const targetHref = dmg?.browser_download_url || data.html_url || RELEASES_FALLBACK;
			if (downloadBtn) downloadBtn.href = targetHref;
			if (navDownloadBtn) navDownloadBtn.href = targetHref;
		} catch {
			if (downloadBtn) downloadBtn.href = RELEASES_FALLBACK;
			if (navDownloadBtn) navDownloadBtn.href = RELEASES_FALLBACK;
		}
	}

	loadLatestRelease();
})();
