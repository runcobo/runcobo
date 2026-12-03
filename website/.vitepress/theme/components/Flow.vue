<script setup lang="ts">
import { provide } from 'vue'

const props = defineProps<{ vertical?: boolean }>()
provide('flowVertical', !!props.vertical)
</script>

<template>
  <div class="flow" :class="vertical ? 'is-vertical' : 'is-horizontal'">
    <slot />
  </div>
</template>

<style>
.flow {
  display: flex;
  margin: 24px 0;
  counter-reset: flow-step;
}
.flow.is-horizontal {
  flex-direction: row;
  align-items: stretch;
}
.flow.is-vertical {
  flex-direction: column;
  align-items: stretch;
  max-width: 520px;
}
@media (max-width: 767px) {
  .flow.is-horizontal {
    flex-direction: column;
  }
}
</style>
