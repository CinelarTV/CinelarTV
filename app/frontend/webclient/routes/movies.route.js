import CatalogByType from '../views/CatalogByType.tsx'

export default {
    name: 'catalog.movies',
    path: '/movies',
    component: CatalogByType,
    props: {
        endpoint: '/movies.json',
        title: 'Películas',
        icon: 'clapperboard'
    },
    meta: {
        requiresAuth: true
    }
}
