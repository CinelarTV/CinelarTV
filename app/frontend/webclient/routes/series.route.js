import CatalogByType from '../views/CatalogByType.tsx'

export default {
    name: 'catalog.series',
    path: '/series',
    component: CatalogByType,
    props: {
        endpoint: '/series.json',
        title: 'Series',
        icon: 'playSquare'
    },
    meta: {
        requiresAuth: true
    }
}
