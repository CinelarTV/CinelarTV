import { defineComponent, PropType } from 'vue';
import CIcon from './c-icon.vue';

export interface ContentBadgeData {
    key?: string;
    badge_type: string;
    label: string;
    icon?: string;
    color?: string;
    source?: 'manual' | 'automatic';
}

/**
 * Etiqueta de contenido (estilo Prime Video): esquina superior de la tarjeta.
 * Los badges manuales respetan color/icono del admin; los automáticos usan
 * el estilo por defecto.
 */
export default defineComponent({
    name: 'ContentBadge',
    props: {
        badge: {
            type: Object as PropType<ContentBadgeData>,
            required: true,
        },
        size: {
            type: String as PropType<'sm' | 'md'>,
            default: 'sm',
        },
    },
    setup(props) {
        return () => {
            const badge = props.badge;
            const style = badge.color ? { color: badge.color, borderColor: `${badge.color}66` } : undefined;

            return (
                <span
                    class={[
                        'ctv-content-badge',
                        `ctv-content-badge--${props.size}`,
                        { 'ctv-content-badge--manual': badge.source === 'manual' },
                    ]}
                    style={style}
                    title={badge.label}
                >
                    {badge.icon && <CIcon icon={badge.icon} size={props.size === 'sm' ? 10 : 12} />}
                    <span class="ctv-content-badge__label">{badge.label}</span>
                </span>
            );
        };
    },
});