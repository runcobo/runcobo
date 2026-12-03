import DefaultTheme from 'vitepress/theme'
import type { Theme } from 'vitepress'
import 'virtual:group-icons.css'
import './custom.css'
import Flow from './components/Flow.vue'
import FlowStep from './components/FlowStep.vue'

export default {
  extends: DefaultTheme,
  enhanceApp({ app }) {
    app.component('Flow', Flow)
    app.component('FlowStep', FlowStep)
  },
} satisfies Theme
