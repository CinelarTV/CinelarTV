import { computed, defineComponent } from 'vue';
import { RouterLink, useRoute } from 'vue-router';
import { useSiteSettings } from '@/app/services/site-settings';
import { useCurrentUser } from '@/app/services/current-user';
import CIcon from '@/components/c-icon.vue';

type NavItem = {
    key: string;
    to: string;
    icon: string;
    label: string;
    match: (path: string) => boolean;
    enabled?: boolean;
};

export default defineComponent({
    name: 'MobileBottomNav',
    setup() {
        const route = useRoute();
        const { siteSettings } = useSiteSettings();
        const currentUserStore = useCurrentUser();

        const navItems = computed<NavItem[]>(() => {
            const items: NavItem[] = [
                {
                    key: 'home',
                    to: '/',
                    icon: 'home',
                    label: 'Inicio',
                    match: (path: string) => path === '/',
                },
                {
                    key: 'movies',
                    to: '/movies',
                    icon: 'clapperboard',
                    label: 'Películas',
                    match: (path: string) => path === '/movies',
                },
                {
                    key: 'series',
                    to: '/series',
                    icon: 'playSquare',
                    label: 'Series',
                    match: (path: string) => path === '/series',
                },
                {
                    key: 'explore',
                    to: '/explore/browse',
                    icon: 'telescope',
                    label: 'Explorar',
                    match: (path: string) => path.startsWith('/explore'),
                },
                {
                    key: 'search',
                    to: '/search',
                    icon: 'search',
                    label: 'Buscar',
                    match: (path: string) => path.startsWith('/search'),
                },
                {
                    key: 'history',
                    to: '/history',
                    icon: 'clock',
                    label: 'Historial',
                    enabled: Boolean(currentUserStore.currentUser?.current_profile),
                    match: (path: string) => path.startsWith('/history'),
                },
                {
                    key: 'live-tv',
                    to: '/live_tv',
                    icon: 'cast',
                    label: 'Live TV',
                    enabled: Boolean(siteSettings?.enable_live_tv),
                    match: (path: string) => path.startsWith('/live_tv'),
                },
            ];

            return items.filter(item => item.enabled !== false);
        });

        const isActive = (item: NavItem) => item.match(route.path);
        const activeIndex = computed(() => {
            const index = navItems.value.findIndex(item => isActive(item));
            return index >= 0 ? index : 0;
        });
        const isCompact = computed(() => navItems.value.length > 5);

        return () => (
            <nav class="mobile-bottom-nav" aria-label="Navegacion principal movil">
                <div
                    class={[
                        'mobile-bottom-nav__inner',
                        isCompact.value && 'mobile-bottom-nav__inner--compact',
                    ]}
                    style={{
                        '--mobile-nav-count': String(navItems.value.length),
                        '--mobile-nav-active-index': String(activeIndex.value),
                        '--mobile-nav-gap': isCompact.value ? '3px' : '6px',
                        '--mobile-nav-padding-x': isCompact.value ? '6px' : '10px',
                    }}
                >
                    <span class="mobile-bottom-nav__active-pill" aria-hidden="true" />
                    {navItems.value.map(item => (
                        <RouterLink
                            key={item.key}
                            to={item.to}
                            class={[
                                'mobile-bottom-nav__item',
                                isActive(item) && 'mobile-bottom-nav__item--active',
                            ]}
                        >
                            <span class="mobile-bottom-nav__icon-wrap">
                                <CIcon icon={item.icon} size={22} class="icon mobile-bottom-nav__icon" />
                            </span>
                            <span class="mobile-bottom-nav__label">{item.label}</span>
                        </RouterLink>
                    ))}
                </div>
            </nav>
        );
    },
});
