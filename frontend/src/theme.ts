import { createSystem, defaultConfig, defineConfig } from '@chakra-ui/react'

export const system = createSystem(defaultConfig, defineConfig({
  theme: { tokens: { fonts: { body: { value: '"Segoe UI", system-ui, sans-serif' } } } },
}))
