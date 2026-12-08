import History from '../views/History.tsx'

export default {
    name: 'watch.history',
    path: '/history',
    component: History,
    meta: {
        requiresAuth: true
    }
}
