# Monitora Processo

Monitor de processos para Windows com painel de CPU, memória, contagem simultânea, gráficos e histórico local.

## Executar

Baixe `Monitora_Processo.exe` na página de Releases e execute no Windows com Windows PowerShell 5.1 disponível. Os históricos e logs são gravados na pasta do programa.

## Atualizações automáticas

Ao abrir, o executável consulta a última release estável deste repositório. Se houver uma versão superior, baixa o executável e o SHA-256, verifica a integridade e avisa antes de reiniciar. A nova versão abre automaticamente e remove os backups `.previous-<id>` correspondentes ao executável após a janela abrir. Sem internet ou permissão de escrita, a versão atual continua disponível.

O aviso depende do atualizador da versão instalada. Versões anteriores à 1.0.3 podem atualizar sem exibir o aviso.

O SHA-256 protege contra arquivos corrompidos. A autenticidade depende da segurança da conta e das releases do GitHub. Para desativar a consulta, defina `MONITORA_DISABLE_UPDATES=1` no ambiente antes de iniciar.

Versões antigas sem o atualizador precisam receber manualmente a primeira versão com esse recurso.

## Compilar

No Windows, execute `powershell -NoProfile -ExecutionPolicy Bypass -File .\Build.ps1`. O resultado e o SHA-256 ficam em `dist/`. São necessários Windows PowerShell 5.1 e o compilador do .NET Framework 4.

## Publicar uma versão

1. Atualize `VERSION` com uma versão maior no formato `major.minor.patch`.
2. Faça commit das alterações e envie a branch.
3. Crie e envie uma tag correspondente, como `v1.0.1`.

O GitHub Actions compila e publica a release com os dois arquivos usados pelo atualizador. Confira a execução em Actions e a release resultante.
