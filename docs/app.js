(() => {
	const REPO = 'onbdru/ftpBeam';
	const RELEASES_FALLBACK = `https://github.com/${REPO}/releases/latest`;
	const API_LATEST = `https://api.github.com/repos/${REPO}/releases/latest`;

	// --- 1. Color scheme toggle (system vs opposite override) ---
	const metaScheme = document.querySelector('meta[name="color-scheme"]');
	const themeBtn = document.getElementById('theme-toggle');
	const systemDarkQuery = window.matchMedia('(prefers-color-scheme: dark)');

	function getSystemScheme() {
		return systemDarkQuery.matches ? 'dark' : 'light';
	}

	function getRenderedScheme() {
		const stored = (() => {
			try {
				return localStorage.getItem('color-scheme');
			} catch {
				return null;
			}
		})();
		return stored === 'light' || stored === 'dark' ? stored : getSystemScheme();
	}

	function applySchemeMeta(value) {
		if (!metaScheme) return;
		metaScheme.content =
			value === 'light' || value === 'dark' ? value : 'light dark';
		if (themeBtn) {
			const rendered = getRenderedScheme();
			themeBtn.setAttribute(
				'aria-pressed',
				String(value === 'light' || value === 'dark'),
			);
			themeBtn.setAttribute(
				'aria-label',
				rendered === 'dark' ? 'Switch to light theme' : 'Switch to dark theme',
			);
		}
	}

	if (themeBtn) {
		applySchemeMeta(metaScheme?.content ?? 'light dark');
		themeBtn.addEventListener('click', () => {
			const target = getRenderedScheme() === 'dark' ? 'light' : 'dark';
			const system = getSystemScheme();
			try {
				if (target === system) {
					localStorage.removeItem('color-scheme');
					applySchemeMeta('light dark');
				} else {
					localStorage.setItem('color-scheme', target);
					applySchemeMeta(target);
				}
			} catch {
				applySchemeMeta(target === system ? 'light dark' : target);
			}
		});

		window.addEventListener('storage', (event) => {
			if (event.key === 'color-scheme') {
				applySchemeMeta(event.newValue ?? 'light dark');
			}
		});
	}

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
			? lang === 'ru'
				? 'Скопировано'
				: 'Copied'
			: lang === 'ru'
				? 'Ошибка копирования'
				: 'Copy failed';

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

		timers.set(
			button,
			setTimeout(() => {
				button.removeAttribute('data-copied');
				button.removeAttribute('data-failed');
				if (tip) tip.textContent = '';
			}, 2000),
		);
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

	document.addEventListener(
		'command',
		(event) => {
			if (event.command?.startsWith('--copy')) {
				copyFromTarget(event.source, event.target);
			}
		},
		true,
	);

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
			'hero.badge': 'macOS 14.0+ · Apple Silicon (arm64) · Open Source',
			'hero.title': 'Fast, native FTP & SFTP for macOS.',
			'hero.subtitle':
				'A lightweight dual-pane file manager built in pure Swift. Citadel SFTP, libcurl FTP/FTPS, external editor auto-upload, and macOS Keychain — with zero Electron bloat.',
			'hero.download': 'Download for macOS',
			'hero.github': 'View on GitHub',
			'hero.meta': 'Free & Open Source · arm64 .dmg',
			'showcase.pill': '24.8 MB/s · 2 files',
			'showcase.note':
				'Interactive preview · Add real screenshots to docs/assets/screenshot.png anytime.',
			'm.1.title': '100% Native Swift',
			'm.1.sub': 'SwiftUI + AppKit, zero Electron',
			'm.2.title': 'SFTP · FTP · FTPS',
			'm.2.sub': 'Citadel & libcurl engines',
			'm.3.title': 'Dual-Pane & Finder',
			'm.3.sub': 'Server ↔ Server & Drag & Drop',
			'm.4.title': 'macOS Keychain',
			'm.4.sub': 'TOFU host verification',
			'features.title': 'Built for speed and clarity',
			'features.sub':
				'Everything you need for daily server work without cloud lock-in or visual noise.',
			'f1.title': 'SFTP, FTP & FTPS',
			'f1.desc':
				'Connect via SFTP (password or SSH key + passphrase), plain FTP, or FTPS Explicit & Implicit TLS.',
			'f2.title': 'Independent Dual Panes',
			'f2.desc':
				'Switch either pane between Bookmarks, Local FS, or Remote Server — including Server ↔ Server transfers and Finder drops.',
			'f3.title': 'TOFU Trust & Keychain',
			'f3.desc':
				'Verify SSH host keys and self-signed TLS certificates on first connect. Secrets stay strictly in macOS Keychain.',
			'f4.title': 'Live External Editing',
			'f4.desc':
				'Open remote files in VS Code, Sublime, or TextEdit. Saving with Cmd + S automatically uploads changes back.',
			'f5.title': 'Queue, CHMOD & ZIP',
			'f5.desc':
				'Live transfer queue with MB/s & ETA, conflict modal, recursive CHMOD, and remote ZIP/Extract over SSH.',
			'f6.title': 'Manual WebDAV Sync',
			'f6.desc':
				'Back up bookmarks to Yandex.Disk or any WebDAV server on demand with conflict resolution and JSON Export/Import.',
			'qs.title': 'First Launch (Gatekeeper)',
			'qs.sub':
				'FTP Beam is free open-source software signed with an ad-hoc signature. After dragging FTP Beam.app into Applications, clear the quarantine flag once:',
			'qs.step1.title': 'Option 1 — Terminal (fastest)',
			'qs.step1.desc':
				'Run this command once after moving the app to /Applications:',
			'qs.step2.title': 'Option 2 — System Settings',
			'qs.step2.desc':
				'Try opening FTP Beam, then go to System Settings → Privacy & Security → Security and click Open Anyway.',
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
		},
		ru: {
			'nav.features': 'Возможности',
			'nav.quickstart': 'Запуск',
			'nav.shortcuts': 'Клавиши',
			'hero.badge': 'macOS 14.0+ · Apple Silicon (arm64) · Open Source',
			'hero.title': 'Быстрый нативный FTP и SFTP для macOS.',
			'hero.subtitle':
				'Лёгкий двухпанельный файловый менеджер на чистом Swift. SFTP на базе Citadel, FTP/FTPS через libcurl, автозагрузка из внешнего редактора и macOS Keychain — без Electron.',
			'hero.download': 'Скачать для macOS',
			'hero.github': 'Открыть GitHub',
			'hero.meta': 'Бесплатно и Open Source · arm64 .dmg',
			'showcase.pill': '24.8 МБ/с · 2 файла',
			'showcase.note': 'Интерактивное превью',
			'm.1.title': 'Чистый Swift',
			'm.1.sub': 'SwiftUI + AppKit, без Electron',
			'm.2.title': 'SFTP · FTP · FTPS',
			'm.2.sub': 'Движки Citadel и libcurl',
			'm.3.title': '2 панели и Finder',
			'm.3.sub': 'Сервер ↔ Сервер и Drag & Drop',
			'm.4.title': 'macOS Keychain',
			'm.4.sub': 'TOFU-проверка хостов',
			'features.title': 'Создан для скорости и порядка',
			'features.sub':
				'Всё нужное для ежедневной работы с серверами без облачных привязок и лишнего шума.',
			'f1.title': 'SFTP, FTP и FTPS',
			'f1.desc':
				'Подключение по SFTP (пароль или SSH-ключ с passphrase), FTP и FTPS (Explicit / Implicit TLS).',
			'f2.title': 'Независимые панели',
			'f2.desc':
				'Любая панель переключается в Закладки, Локальную ФС или Сервер — включая передачу Сервер ↔ Сервер и перетягивание из Finder.',
			'f3.title': 'TOFU и macOS Keychain',
			'f3.desc':
				'Проверка SSH-отпечатков и TLS-сертификатов при первом входе. Пароли хранятся только в системном Keychain.',
			'f4.title': 'Редактирование на лету',
			'f4.desc':
				'Открывайте удалённые файлы в VS Code, Sublime или TextEdit — при сохранении (Cmd + S) файл сам улетает на сервер.',
			'f5.title': 'Очередь, CHMOD и ZIP',
			'f5.desc':
				'Живая очередь со скоростью и ETA, окно конфликтов, рекурсивный CHMOD и ZIP-архивы по SSH.',
			'f6.title': 'Синхронизация WebDAV',
			'f6.desc':
				'Ручная синхронизация закладок с Яндекс.Диском или любым WebDAV-сервером с выбором стороны конфликта + JSON.',
			'qs.title': 'Первый запуск (Gatekeeper)',
			'qs.sub':
				'FTP Beam — бесплатный open-source проект с ad-hoc подписью. После переноса FTP Beam.app в Программы снимите карантин один раз:',
			'qs.step1.title': 'Способ 1 — Терминал (быстрее всего)',
			'qs.step1.desc':
				'Выполните команду один раз после копирования приложения в /Applications:',
			'qs.step2.title': 'Способ 2 — Системные настройки',
			'qs.step2.desc':
				'Попробуйте открыть FTP Beam, затем перейдите в Системные настройки → Конфиденциальность и безопасность → Всё равно открыть.',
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
		},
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
				lang === 'ru'
					? 'Switch language to English'
					: 'Переключить язык на русский',
			);
		}
	}

	const savedLang = (() => {
		try {
			return localStorage.getItem('lang');
		} catch {
			return null;
		}
	})();
	const initialLang =
		savedLang === 'ru' || savedLang === 'en'
			? savedLang
			: navigator.language?.toLowerCase().startsWith('ru')
				? 'ru'
				: 'en';
	applyLanguage(initialLang);

	if (langBtn) {
		langBtn.addEventListener('click', () => {
			const next = document.documentElement.lang === 'ru' ? 'en' : 'ru';
			try {
				localStorage.setItem('lang', next);
			} catch {
				/* ignore */
			}
			applyLanguage(next);
		});
	}

	// --- 4. Latest GitHub Release auto-link ---
	const downloadBtn = document.getElementById('download-btn');
	const releaseMeta = document.getElementById('release-meta');

	async function loadLatestRelease() {
		if (!downloadBtn) return;
		try {
			const res = await fetch(API_LATEST, {
				headers: { Accept: 'application/vnd.github+json' },
			});
			if (!res.ok) return;
			const data = await res.json();
			const dmg = Array.isArray(data.assets)
				? data.assets.find((a) => a.name.endsWith('.dmg'))
				: null;
			if (dmg?.browser_download_url) {
				downloadBtn.href = dmg.browser_download_url;
			} else if (data.html_url) {
				downloadBtn.href = data.html_url;
			}
			if (releaseMeta && data.tag_name) {
				const sizeMb = dmg?.size
					? ` · ${(dmg.size / (1024 * 1024)).toFixed(1)} MB`
					: '';
				releaseMeta.textContent = `${data.tag_name}${sizeMb} · arm64 .dmg`;
			}
		} catch {
			downloadBtn.href = RELEASES_FALLBACK;
		}
	}

	loadLatestRelease();

	// --- 5. Use real screenshot if docs/assets/screenshot.png is added ---
	const showcaseBody = document.getElementById('showcase-body');
	if (showcaseBody) {
		const probe = new Image();
		probe.onload = () => {
			probe.className = 'real-screenshot';
			probe.alt = 'FTP Beam macOS application window';
			const frame = showcaseBody.closest('.window-frame');
			if (frame) {
				frame.classList.add('has-screenshot');
				frame.replaceChildren(probe);
			} else {
				showcaseBody.replaceChildren(probe);
			}
			const note = document.querySelector('.screenshot-note');
			if (note) note.hidden = true;
		};
		probe.src = 'assets/screenshot.png';
	}
})();
