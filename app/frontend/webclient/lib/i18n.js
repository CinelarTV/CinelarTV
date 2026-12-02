import I18n from 'i18n-js'
try {
    await import('../i18n/translations')
} catch (error) {
    console.warn("No translations found")
}

import { useSiteSettings } from '../app/services/site-settings'
import { PiniaStore } from '../app/lib/Pinia'
const { siteSettings } = useSiteSettings(PiniaStore)

let preloaded = {}
try {
    const element = document.getElementById('data-preloaded')
    preloaded = element?.dataset?.preloaded ? JSON.parse(element.dataset.preloaded) : {}
} catch (error) {
    console.warn('Could not read preloaded locale data', error)
}

// Regional locales without their own translation file inherit the base language
// (es-MX -> es) until a dedicated locale file is added to config/locales.
for (const entry of preloaded.Locales || []) {
    const code = typeof entry === 'string' ? entry : entry?.code
    if (code && !I18n.translations[code]) {
        const base = code.split('-')[0]
        if (I18n.translations[base]) I18n.translations[code] = I18n.translations[base]
    }
}

I18n.locale = preloaded.currentUser?.locale || siteSettings?.default_locale || 'en'
I18n.defaultLocale = 'en'
I18n.fallbacks = true

window.I18n = I18n

export default {
    // Provide a global method to translate strings
    install: (app) => {
        app.config.globalProperties.$t = I18n.t.bind(I18n)
        app.provide('I18n', I18n)
    }
}
