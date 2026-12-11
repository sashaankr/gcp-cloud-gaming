import { defineConfig } from 'vite'

export default defineConfig({
  build: {
    rolldownOptions: {
      onLog(level, log, handler) {
        // Chakra and Framer Motion annotate client modules. This entry is browser-only.
        if (log.code === 'MODULE_LEVEL_DIRECTIVE' && log.message.includes('use client')) return
        handler(level, log)
      },
      output: {
        codeSplitting: {
          groups: [
            { name: 'ui', test: /node_modules[/\\](@chakra-ui|@ark-ui|@emotion|@zag-js)[/\\]/ },
            { name: 'motion', test: /node_modules[/\\](framer-motion|motion-dom|motion-utils)[/\\]/ },
          ],
        },
      },
    },
  },
})
