import { createRoot } from 'react-dom/client'
import { ChakraProvider } from '@chakra-ui/react'
import { system } from './theme'
import { App } from './App'
import './styles.css'

createRoot(document.getElementById('root')!).render(<ChakraProvider value={system}><App /></ChakraProvider>)
