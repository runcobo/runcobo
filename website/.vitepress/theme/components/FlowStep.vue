<script setup lang="ts">
defineProps<{ title: string; code?: string; note?: string }>()
</script>

<template>
  <div class="flow-step">
    <div class="flow-card">
      <div class="flow-title"><span class="flow-num" />{{ title }}</div>
      <code v-if="code" class="flow-code">{{ code }}</code>
      <div v-if="note" class="flow-note">{{ note }}</div>
    </div>
    <div class="flow-arrow" aria-hidden="true" />
  </div>
</template>

<style>
.flow-step {
  display: flex;
  flex: none;
  min-width: 0;
  counter-increment: flow-step;
}
.flow-card {
  flex: 1;
  min-width: 0;
  padding: 14px 16px;
  border: 1px solid var(--vp-c-divider);
  border-radius: 12px;
  background: var(--vp-c-bg-soft);
  transition: border-color 0.2s;
}
.flow-card:hover {
  border-color: var(--vp-c-brand-1);
}
.flow-title {
  display: flex;
  align-items: center;
  gap: 8px;
  font-size: 14px;
  font-weight: 600;
  line-height: 20px;
  color: var(--vp-c-text-1);
}
.flow-num::before {
  content: counter(flow-step);
  display: inline-flex;
  align-items: center;
  justify-content: center;
  width: 20px;
  height: 20px;
  border-radius: 50%;
  background: var(--vp-c-brand-soft);
  color: var(--vp-c-brand-1);
  font-size: 12px;
  font-weight: 700;
}
.vp-doc .flow-code,
.flow-code {
  display: block;
  margin-top: 8px;
  padding: 0;
  background: none;
  font-family: var(--vp-font-family-mono);
  font-size: 12.5px;
  line-height: 18px;
  color: var(--vp-c-brand-1);
  white-space: pre-wrap;
  overflow-wrap: break-word;
}
.flow-note {
  margin-top: 6px;
  font-size: 13px;
  line-height: 19px;
  color: var(--vp-c-text-2);
}
.flow-arrow {
  flex: none;
  display: flex;
  align-items: center;
  justify-content: center;
  color: var(--vp-c-text-3);
  font-size: 18px;
}
.flow-step:last-child .flow-arrow {
  display: none;
}

/* Horizontal: steps share the row, arrows between them */
.flow.is-horizontal .flow-step {
  flex: 1 1 0;
  flex-direction: row;
  align-items: stretch;
}
.flow.is-horizontal .flow-arrow {
  width: 24px;
}
.flow.is-horizontal .flow-arrow::before {
  content: '→';
}

/* Vertical (and horizontal on small screens): stacked, arrows below */
.flow.is-vertical .flow-step {
  flex-direction: column;
}
.flow.is-vertical .flow-arrow {
  height: 26px;
}
.flow.is-vertical .flow-arrow::before {
  content: '↓';
}
@media (max-width: 767px) {
  .flow.is-horizontal .flow-step {
    flex-direction: column;
  }
  .flow.is-horizontal .flow-arrow {
    width: auto;
    height: 26px;
  }
  .flow.is-horizontal .flow-arrow::before {
    content: '↓';
  }
}
</style>
