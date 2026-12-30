# Escopo e decisões da migração

Referência: `natsuki_atual_godot(1).py`, o GD do ZIP e o banco anexado separadamente. O Python original não foi modificado nem incluído como dependência de execução.

## Sistemas conectados

| Sistema | Implementação entregue |
| --- | --- |
| Conversa | Função assíncrona `conversar()`; histórico curto, sem duplicar a mensagem atual na lista de mensagens; exclusão mútua de requisições |
| Groq | HTTPRequest com thread, timeout, uma nova tentativa para 429/5xx, configuração externa ao script e contabilização do uso real |
| Memória semântica | Consulta global/lexical, chave estável, atualização conservadora, confiança e importância, distinção entre declaração e inferência |
| Episódios | Estados temporários, causa própria do usuário, qualificadores, expiração, promoção e recuperação por relevância |
| Pendências | Barreiras contra hipóteses; resolução limitada aos IDs realmente enviados ao analisador |
| Emoção | Valência e irritação do GD, persistência, decaimento temporal e evento causal com deltas reais depois do clamp |
| Personalidade | Oito dimensões existentes, evidências acumuladas, mínimo de seis observações e mudanças graduais com histórico |
| Hábitos | Reutiliza o Habit Core do GD, incluindo aprendizado linguístico, uso próprio e reflexão |
| Interesses/pensamentos | Autoexpressões da Natsuki, curiosidade/interesse/afinidade e histórico; exposição do usuário não vira automaticamente preferência da personagem |
| Social Core | Mantém o roteador e as instruções de postura/resenha do GD enviado; seriedade e pedidos concretos interrompem a brincadeira |
| Recall | Primeira, última e penúltima fala de cada interlocutor, sessão atual com fallback de sete dias; consulta antes da inserção da pergunta |
| Análise | Schema extraído das definições puras do Python e estendido com irritação; JSON fallback e validação antes da escrita |
| Fila | Persistência, retomada manual limitada e idempotência das análises novas |
| Consolidação | Agrupamento lexical, propostas create/update/merge/deactivate/ignore, validação de alvos e proveniência atômica |
| Relações | API de reconciliação, armazenamento das relações e método local de fusão de duplicatas confirmadas; sem botão de fusão automática |

## Diferenças intencionais

- O Python recebido ativa apenas valência. O GD recebido já acrescenta irritação; essa evolução foi preservada. As demais colunas emocionais antigas continuam no banco, mas não foram reativadas arbitrariamente.
- A identidade e as regras de fala do GD recebido são a base do prompt. Não foram substituídas integralmente pelas strings antigas do Python. Foram acrescentados os estados e dados recuperados.
- A política atual de hábitos do GD foi mantida, inclusive seu bloqueio de algumas abreviações. Ela difere da descoberta linguística da versão Python.
- Episódios vencidos passam para `expired`, em vez de serem apagados fisicamente. Eles deixam de participar da recuperação, mas seus vínculos e a possibilidade de auditoria são preservados. A retenção física pode aumentar o banco ao longo do tempo.
- Estados temporários/qualificadores nunca são promovidos automaticamente a fatos permanentes; análises antigas não reabrem pendências nem mudam o humor atual.
- A busca lexical normaliza acentos e tem limites locais de candidatos. Não são embeddings nem garantia de recuperação de todo fato apenas por sinônimos.
- A pergunta posicional é resolvida antes de ser gravada. Isso corrige o risco de retornar a própria pergunta como “última mensagem”.
- A análise agora recebe prioridade para fatos explícitos mesmo quando a frase começa com cumprimento. Logs técnicos não vão automaticamente para memória.
- Os limites de saída são 500 tokens para conversa e 700 para análise/consolidação, para reduzir respostas/JSON cortados. Isso pode consumir mais que o limite de 160/320 do Python. O diagnóstico usa o consumo retornado pela API.
- Retomada da fila e consolidação estão ligadas a botões; não há agendador remoto contínuo. Isso limita custo e atividade em repouso.
- A interface foi reorganizada em containers para caber na tela. Não usa mais as posições fixas da cena original.
- O addon SQLite do pacote foi limitado a Android ARM64/x86_64 e Linux x86_64. Binários de iOS, macOS, Windows e web foram retirados do pacote para reduzir o download.
- Comandos de terminal, `main()` do Python, autotestes antigos e rotinas corretivas específicas de versões legadas não foram traduzidos como comandos de chat. O projeto usa o esquema atualizado já presente no banco enviado. Um banco de outra versão exige migração própria.
- Os helpers de comportamento do Python que não participavam do prompt compacto não foram copiados um a um. Mantém-se a implementação social atual do GD. A equivalência comportamental total com todas as versões anteriores não foi comprovada.

## Fora desta entrega

Microfone/STT, visão da tela, overlay, avatar 3D, ações Android, modo gravação e serviço de segundo plano. Esses recursos não constavam como implementações funcionais no projeto enviado e precisam de integração própria. O preset Android não é um APK já compilado.

## Validação e limites

Testes executados no Godot 4.7.2 Linux, em modo headless, com o addon SQLite real e cópias isoladas do banco. A Groq foi substituída por respostas simuladas e por um servidor HTTP local nos testes. Nenhuma chave real foi usada.

Isso verifica execução e invariantes locais, não a qualidade das respostas de um modelo remoto nem a interface visual/teclado do A23. É uma implementação integrada para teste, não certificação de paridade integral com o Python.

Referências das APIs consultadas:
- https://docs.godotengine.org/en/latest/classes/class_httprequest.html
- https://github.com/2shady4u/godot-sqlite

## Atualização de voz

Portado `natsuki_voice_atual.py` para `natsuki_voice.gd`, preservando endpoint, header de modelo, reference_id, MP3 e tags emocionais. Reprodução com AudioStreamPlayer, HTTPRequest separado da conversa, timeout de 60 segundos e cancelamento de respostas antigas. Sem repetição automática de requisições de síntese. Configuração Fish nos dados locais, separada da Groq.

Validação adicional: 12 verificações com HTTP local e MP3 sintético, incluindo reprodução iniciada no driver headless, tags, payload, cancelamento, timeout e respostas inválidas. Não houve síntese real Fish nem avaliação auditiva da voz no A23.
