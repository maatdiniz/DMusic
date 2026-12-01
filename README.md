# DMusic

Cliente iOS nativo de streaming de música Hi-Res construído em **Swift / SwiftUI** (zero dependências externas) para servidores **Navidrome / OpenSubsonic v1.16.1**, com motor de mixagem **DJ Automix Dual-Deck** em `AVAudioEngine`, **Smart Shuffle consciente de BPM, Roda de Camelot e Vibe/Timbre**, **Compensação de Volume** e integração nativa com **Last.fm**.

---

## Principais Recursos

- **Streaming Bit-Perfect & Hi-Res:** Reprodução nativa de FLAC, ALAC, AIFF, WAV, M4A e MP3 em qualidade original (`format=raw`) ou transcodificação configurável separadamente para Wi-Fi e Dados Móveis.
- **Reprodução Gapless & Dual-Deck Automix:**
  - `AVQueuePlayer` *gapless* puro quando o Automix está desligado ou em álbuns na ordem original.
  - Motor `AVAudioEngine` **Dual-Deck 48 kHz Stereo** com `AVAudioUnitTimePitch` (rampa de BPM sem alterar tom), EQ de 5 bandas (Troca de Graves / 3 Bandas / Filtros Passa-Alta e Passa-Baixa) e cauda de reverb opcional.
- **Ordenação Inteligente (`SmartShuffler`) com Vibe 24D:**
  - Pontuação de compatibilidade `0–100` combinando **BPM (40 pts)**, **Vibe/Timbre acústico 24D (30 pts)**, **Roda de Camelot 1A–12B (22 pts)** e **Energia (8 pts)**, evitando quebras bruscas de estilo/emoção mesmo quando BPM e tom coincidem.
- **Compensação de Volume (Loudness Normalization):**
  - Medição de Loudness Integrada em **LUFS segundo norma ITU-R BS.1770-4** com filtro K (shelf de agudos + passa-alta de 38 Hz), medição de True Peak e cache persistente em disco (`Caches/loudness.json`). 4 níveis nos Ajustes (*Desligada*, *Baixo `-16 LUFS`*, *Médio `-14 LUFS`*, *Alto `-11 LUFS`*) e proteção anti-clipping em `-0.5 dBFS`.
- **Espectrograma Rolante & Alinhamento de Batidas (Estilo Rekordbox):**
  - Visualização opcional na tela de reprodução com espectrograma em tempo real de Deck A e Deck B de borda a borda, zoom dinâmico em compassos (`4 / 6 / 10 BARS`), alinhamento de fase periódico em grade de 4 compassos (16 batidas), servo PLL de microajuste de fase de bumbos e contagem regressiva de compassos para o mix.
- **Central de Gêneros & Foco no Automix:** famílias e subgêneros de gênero com ajuste manual por faixa/álbum, capas coloridas na tela Início para tocar cada gênero (gapless ou Automix) e opção de focar o Mix DJ no gênero da faixa inicial.
- **Offline Primeiro:** Downloads permanentes sem transcodificação, cache LRU configurável de faixas recentes e cache persistente de capas.
- **AirPlay Áudio, Bluetooth & Now Playing:** Integração completa com `MPNowPlayingInfoCenter`, `MPRemoteCommandCenter` (Tela Bloqueada, AirPlay Áudio e Now Playing do CarPlay) e recuperação transparente em trocas de rota Bluetooth sem reiniciar a faixa.
- **Last.fm + Sanitização de Tags:** Autenticação nativa `auth.getMobileSession`, fila offline persistente, regra oficial de 50%/4 min e normalização avançada de tags (Unicode NFC, artista principal, remoção de sufixos de remaster/deluxe).

---

## Histórico de Versões

> **Nota sobre o versionamento:** O histórico abaixo organiza a evolução real do projeto em duas grandes eras contínuas, sem saltos de numeração:
> - **Era v1.x (v1.0 a v1.8):** A fundação do streaming Hi-Res, recursos offline, Last.fm, rebrand para DMusic e os primeiros experimentos e tentativas de mixagem DJ. Itens experimentais que foram posteriormente descontinuados ou reformulados estão devidamente tachados com suas explicações.
> - **Era v2.x (a partir da v2.0):** A grande virada arquitetural do **Automix v2** (onde a análise passou a ser pré-computada em grade constante pelo servidor, a CPU despencou de 41% para 11%, os pratos de vinil deram lugar ao novo palco de meias capas retas e o espectrograma estilo Rekordbox entrou em ação).

### v2.9 (Atual) — Atraso do AirPlay, Espaçamento de Artistas, Fila Mais Precisa e Opção IA Mix (beta)
- **Atraso do AirPlay:** o espectrograma e o contador `BAR` passam a compensar a latência de saída (AirPlay usa o maior entre o valor do sistema e o configurado em Ajustes, padrão 2000 ms), com suavização e reinício ao trocar de saída.
- **Sem o mesmo artista ou álbum em seguida:** a pontuação do `SmartShuffler` penaliza o mesmo álbum (−30) e o mesmo artista (−22), e uma passada final espaça repetições em qualquer fila aleatória (com ou sem Automix).
- **Fila mais precisa:** a pontuação de cada par é calculada uma única vez; o reparo ganhou otimização por programação dinâmica em janelas de 9 faixas; "Perfeita" e "Revisar" no Auditor de transições alimentam um k-NN que ajusta a pontuação (`GET /api/transition-feedback/examples` no servidor).
- **IA Mix (beta):** nova capa no fim da galeria de gêneros que monta uma playlist a partir de um pedido em texto, no aparelho. A playlist fica salva (ver faixas, começar de qualquer uma, remover, reordenar, renomear, gerar de novo), o player mostra "Tocando do mix de IA de…" e há botões de gostei e não gostei. Só carrega quando a tela é aberta.

### v2.8 — Foco por Energia, Barras Planas em Todo o App e Editor com Preparação em Cache
- **Energia da faixa como critério do mix:** "Focar em…" e "Só…" (no menu do Mix DJ de uma faixa e no Modo DJ da fila) ganharam a opção **Energia da faixa**, mostrando a energia da análise (baixa/média/alta e o valor). *Focar* soma até +15 pontos à pontuação do `SmartShuffler` para faixas de energia parecida e tira até 15 das distantes; *Só* mantém no pool só as faixas a ±0,15 de energia (amplia para ±0,25 se sobrarem poucas).
- **Fim dos botões de vidro (Liquid Glass) na navegação:** voltar e "…" de álbuns, artistas, playlists, gêneros, Last.fm, guia e log, e os botões Cancelar/OK das folhas, agora são botões planos do tema do app (`flatNavigationBar` / `flatSheetBar`), com o gesto de deslizar da borda para voltar preservado.
- **Editor de transição com preparação em cache:** ao abrir, usa o que já está em cache ou em downloads, baixa as duas faixas para o cache se faltar, extrai as ondas em paralelo (com cache em disco) e roda a análise local do aparelho para a faixa que o servidor ainda não analisou, com indicador na tela; a edição acontece depois, sem trabalho pesado em segundo plano.

### v2.7 — Contagem de Compassos, Grade desde a Primeira Batida e Edição de Transição por Arrasto
- **Grade desde a primeira batida:** o analisador descartava a batida (e o compasso) que caem quase em 0 s, porque o deslocamento de fase de alguns ms os tornava negativos; por isso o compasso 1 começava no segundo compasso forte (caso "Da Fonk"). Agora a grade guarda uma batida a mais antes do zero (`postprocess.py`) e o servidor repõe as batidas/compassos que faltam ao servir análises antigas (`/api/track`, só grades constantes), sem reanalisar a biblioteca. O cache de grades do app foi renovado.
- **Contagem `BAR compasso.batida`** (1.1, 1.2, 1.3, 1.4, 2.1 …) no cabeçalho do espectrograma, sem compasso 0 (uma anacruse inicial forma o compasso 1), fixa no canto direito; a etiqueta do mix ("MIX EM 4.4 … 1.1" e "N.B/total BARS") ocupa o espaço ao lado dela. Com um deck só, a contagem tem linha própria sob o raio e o seletor de compassos.
- **Espectrograma:** linhas de compasso brancas (as de batida seguem como estavam) e agulha em laranja suave; sem números sobre as linhas, para ficar leve.
- **Editor de transição:** **Match de beats** na receita do par (desligado = crossfade sem acertar o andamento), linha **Loop** em cinza (reservada para o futuro), folhas de opções com paginação entre Volume/EQ/Filtrar/Efeitos, folha de duração (2, 4, 8, 16 compassos), predefinições Dissolver, Surgir e Crescendo, e **arrastar as ondas de A e de B** para ajustar a saída e a entrada em compassos inteiros, com encaixe na grade e retorno tátil.
- **Prévia da transição:** agulha azul discreta (igual à da tela de reprodução, sem neon nem piscar), de movimento contínuo, começando um pouco antes do que aparece na tela e seguindo com a faixa B até apertar parar.

### v2.6 — Prévia Isolada da Transição, Onda de 4 Bandas e Barras Planas
- **Prévia da transição sem tocar na fila:** no editor da Auditoria, o botão de play inicia a transição num motor de áudio próprio (`startTransitionPreview`): começa 2 compassos antes da zona de mixagem, passa por ela e segue com a faixa B até apertar **parar** (que ocupa o lugar do play). A reprodução principal é pausada durante a prévia e retomada ao parar; a fila e a faixa atual não são alteradas. Uma **agulha branca** percorre o canvas, antes das barras da mistura, por elas e depois com a faixa B.
- **Onda de 4 bandas e paleta própria:** a análise espectral ganhou a banda de ar (graves 20–250 Hz, médios 250–2500 Hz, presença 2500–6000 Hz, ar 6000–16000 Hz), cache `.wf` em novo formato (caches antigos de 3 bandas são refeitos) e um degradê frio e coeso (índigo → azul → turquesa → gelo), `WavePalette`, usado no espectrograma, na barra de visão geral e no editor.
- **Espectrograma estável e leve:** voltou às imagens pré-desenhadas (a versão vetorial tremia ao ritmo da música, ruim para labirintite/fotossensibilidade); a leitura do atraso de Bluetooth saiu da thread principal (causava quedas de quadro a cada segundo) e canais opacos não usam mais camadas fora da tela. O piscar neon passa a respeitar "Reduzir Movimento" do iOS.
- **Barras superiores planas:** as telas de Auditoria trocaram os botões de vidro (Liquid Glass) da barra de navegação por voltar, apagar e salvar planos do tema do app (`FlatTopBar`), preservando o deslizar da borda para voltar.
- **Editor com a tipografia do sistema:** predefinições e linhas Volume/EQ/Filtrar/Efeitos usam fontes e tamanhos do app.
- **Modo nerd:** gráfico de **memória RAM** no lugar do de fase (escala pela variação real).

### v2.5 — Espectrograma Leve de 3 Cores, Correção do Blip na Saída da Faixa A e Compensação Suave de Bluetooth
- **Espectrograma muito mais leve (`WaveBitmaps`):** a onda e a barra de visão geral de cada faixa são desenhadas uma só vez, fora da thread principal, em imagens (1024 colunas ≈ 20 s cada); a cada quadro o espectrograma só posiciona 1–3 imagens em vez de redesenhar ~500 retângulos por canal e percorrer todas as colunas da faixa na barra de baixo. Cabeçalho e barra de visão geral passaram a atualizar 5×/s; só a onda roda a 30/60 fps.
- **Onda de 3 cores em linhas contínuas, estilo Rekordbox:** graves em azul, médios em laranja e agudos em branco, em 3 camadas sobrepostas e suavizadas (média móvel de ~100 ms), em vez de uma mistura de cores por coluna e de barras separadas.
- **Fim do blip na saída da faixa A:** o volume do deck é aplicado na entrada do mixer, depois do TimePitch/EQ/reverb, que guardam ~100 ms de áudio; ao promover a faixa B o motor devolvia o volume da A a 100% e esse resto vazava (a "última batida"). Agora `resetDeckNode` esvazia as unidades de efeito e o deck que sai fica mudo até ser reaproveitado (também no seek durante a mixagem).
- **Compensação de Bluetooth suave e única:** o atraso de saída é medido a cada 1 s e aplicado com filtro e limite de 20 ms/s (a onda se adianta ou atrasa aos poucos); o canal da faixa que entra recebe a mesma compensação da faixa A, inclusive antes de começar, sem salto nem duas compensações ao mesmo tempo.
- **Modo nerd:** véu limitado à região livre do palco (não cobre os botões de cima) e texto do topo do véu até onde acaba a visualização do espectrograma.

### v2.4 — Corte Seco, Aprendizado por Exemplos, Editor de Transição, Espectrograma Afinado e Modo Nerd
- **Corte seco para batidas parecidas:** quando os andamentos ficam a até 2,5%, o bumbo é forte nas duas pontas e não há voz nas duas faixas ao mesmo tempo, o servidor planeja 8 compassos com `cut_in_offbeat_out` + `instant_bass_swap`: a B entra de uma vez, encaixada na batida da A, com a troca de graves em ~1/8 de compasso; as duas se somam e a A sai num fade de 2 batidas que termina entre dois bumbos (nunca em cima de um). Cerca de 59% dos pares de BPM parecido viram corte nos testes.
- **Sem abafar e sem abaixar:** os filtros passa-alta/baixa saíram do padrão do servidor (`filter_style = none` em todo beatmatch) e a compensação de potência de −3 dB foi removida: as faixas se somam e o limiter do master protege o pico. As curvas de volume/EQ/filtro agora vivem em `TransitionShapes` (compartilhadas entre motor e prévia).
- **BPM local da janela do mix:** o plano usa o BPM da regressão das batidas na janela de entrada/saída (`_local_bpm`), corrigindo faixas de grade `variable` cujo BPM global errava 1–5%.
- **Aprendizado por exemplos (vizinhos mais próximos):** "Marcar como Perfeita e aprender" no auditor (e no menu de segurar do histórico) trava a receita exata do par e envia o exemplo a `POST /api/transition-feedback`; o servidor guarda as características do par (diferença de BPM, tom, energia, vibe) em `transition_feedback` e reaproveita a receita em pares muito parecidos (distância ≤ 0,12). Falhas do aprendizado nunca impedem o plano de sair.
- **Editor de transição no estilo Spotify:** na Auditoria, faixas A e B empilhadas com o espectro RGB ao redor da janela da mixagem, curvas de volume (azul), EQ (amarelo) e filtro (rosa) por cima, botão de play (salva e toca a transição), chip de compassos, predefinições (Sobrepor, Fade, Corte seco…) e linhas Volume/EQ/Filtrar/Efeitos.
- **Espectrograma:** piscar neon branco atrás da agulha a cada batida (mais largo e forte no 1 do compasso, só no deck que toca, com botão para ligar/desligar); contagem compasso.batida (`1.1 … N.4` na mixagem e `4.4 … 1.1` nos 4 últimos compassos antes dela); **compensação do atraso de saída (Bluetooth/AirPlay)** pela latência da sessão de áudio; aviso "GRADE LOCAL" quando a grade não é a do servidor.
- **Gestos fluidos:** arrastar a tela de reprodução para o miniplayer virou um modificador isolado (sem reavaliar a tela inteira a cada toque), e o deslizar da capa sai antes de trocar a faixa e a nova entra pelo lado oposto.
- **Modo nerd:** botão discreto na fila liga um véu de 65% (fixo, canto a canto) por cima da capa ou do espectrograma com gráficos ao vivo de CPU, FPS e erro de fase, mais motor, plano da mixagem, rota e latência de áudio, memória, térmico, bateria, rede e latência até o servidor; o histórico sobrevive à troca de visualização e o toque dentro do painel nunca minimiza a tela.
- **Aparência OLED:** novo tema `AppTheme` (Escuro Padrão ou Preto Absoluto) selecionável em Ajustes, com contornos finos de alto contraste nas superfícies.

### v2.3 — Central de Gêneros, Foco de Gênero no Automix e Listas Enxutas
- **Gêneros em famílias e subgêneros (`GenreFamily` / `GenreTaxonomy`):** as tags soltas do Navidrome (`getGenres`, `genre`, lista OpenSubsonic `genres`) são agrupadas em 13 famílias (House, Techno, Trance, Drum & Bass, Bass, Eletrônica, Hip-Hop, Funk/Brasil, R&B, Pop, Rock, Latina, Outros) com subgêneros (Deep House, Tech House, Melodic Techno…). Uma tag pode valer para várias famílias (Tech House → House + Techno) e uma música com várias tags entra em todas. Cada família conhece suas vizinhas.
- **Ajustes manuais por tag, música e álbum (`GenreOverrides` / `GenreAssignments`):** menu **Gêneros** na faixa, no player e no álbum para incluir ou tirar a música/álbum de qualquer família, com "Restaurar automático". Os ajustes alimentam os mixes por gênero e o Automix.
- **Tela Início com Mixes por Gênero:** fileira de capas com o ícone do app (círculo + barras desenhado em SwiftUI, `DMusicMark`) na cor de cada família, com ▶ (gapless embaralhado) e ⚡ (Automix) embutidos; capa final abre a biblioteca com todos os gêneros e a tela de ajuste de tags. Pools pequenos (< 40 faixas) são ampliados com famílias vizinhas e o usuário é avisado.
- **Foco de gênero no Mix DJ:** ao iniciar um Mix DJ a partir de uma faixa, o app pergunta como montar a fila — **Focar em** um gênero (ou todos) da faixa, **Só** o(s) gênero(s) escolhido(s) ou **Variar entre gêneros**. O `SmartShuffler` ganhou o termo de afinidade de gênero (+12 a −22 pts, considerando também a família da faixa inicial) e o botão **Modo DJ** da fila oferece as mesmas opções de reordenação. A escolha mais frequente do usuário vem marcada como sugestão.
- **Tocar junto com outros apps:** opção nos Ajustes (`AVAudioSession.mixWithOthers`) com aviso em popup sobre a possível perda dos controles na Tela Bloqueada.
- **Listas de faixas enxutas (`SongRow`):** altura fixa por linha, selo **E** de conteúdo explícito (`explicitStatus` do OpenSubsonic), etiqueta **HI-RES**, BPM e tom Camelot numa coluna fixa à direita em duas linhas (qualidade/BPM/tom em cima, favorita/download/duração embaixo) e número da faixa vindo da tag ID3.
- **Auditoria de Transições:** tela nos Ajustes para julgar cada transição (Perfeita / Ajustada / Revisar) e guardar receitas.
- **Analisador:** relança automaticamente na `.venv` local e passa a incluir a biblioteca do Apple Music (iTunes), ignorando duplicatas do Soulseek.

### v2.2 — Limpeza Estrutural, `CoverStageView` e Otimização de Estado `@Observable`
- **Consolidação do Palco de Capas (`CoverStageView`):** Remoção definitiva de todo o código legado da era dos pratos giratórios (`DJDeckStageView` / `DJDualJogStageView`, interpolação circular de vinil e constantes de morph), renomeando o módulo e seus estados para `CoverStageView`, `CoverStageMode`, `CoverStageMetrics` e `CoverBPMChip`.
- **Fim de Invalidações `@Observable` a 60 Hz:** Eliminação de `transitionMixProgress` / `onMixProgress` (que mutavam o `AudioPlayerManager` 60 vezes por segundo durante toda a mixagem sem nenhuma View consumidora) e remoção do array observável `eventLogs` (`AutomixEventLog`), direcionando os logs diretamente ao `AppLogger` sem re-renderizar a árvore SwiftUI.
- **Remoção de Código Legado v1.x (-310 linhas líquidas):** Exclusão de 10 métodos órfãos de ordenação harmônica e cálculo de fase da antiga v1.2 em `TrackAnalysisStore`, limpeza de `TrackMixBadgeView` no `NowPlayingView` e simplificação de `CoverArtView` e `SmartShuffler`.
- **Guia e Ajustes Atualizados:** `AutomixGuideView` e `SettingsView` revisados para documentar o Palco de Meias Capas com Halo LED, o Espectrograma RGB estilo Rekordbox e a pontuação real de 0–100 pts do `SmartShuffler` com Vibe 24D.

### v2.1 — Espectrograma Rekordbox, Alinhamento 4-Bar e Transição Suave
- **Espectrograma Rolante em Tempo Real:** Visualização opcional estilo Rekordbox/djay Pro com formas de onda dinâmicas dos Decks A e B de borda a borda, zoom em compassos (`4 / 6 / 10 BARS`) e contagem regressiva de compassos para o início e término da mixagem.
- **Phase Lock de 4 Compassos (16 Batidas):** Trava periódica que impede entradas desalinhadas no meio de uma frase musical, garantindo sincronia perfeita no tempo 1 do compasso.
- **Servo PLL de Fase & BPM Local:** Microajuste em tempo real de fase de bumbos e interpolação de BPM local na janela de transição para compensar faixas de andamento variável.
- **Saída Musical Gradual:** Decaimento em curva cosseno suave no terço final da transição (mantendo presença e energia até 70% da mistura), eliminando saídas secas ou cortes bruscos.

### v2.0 — A Grande Virada: Automix v2 (Servidor Decide, App Executa)
- **Ruptura Arquitetural de Mixagem:** Fim da dependência de análise pesada em tempo real no iPhone; o servidor passou a ser a fonte de verdade absoluta com grade de tempo constante por regressão (`postprocess.py`), detecção de tempo 1 por múltiplos critérios, seções no downbeat e separação `demucs` para detecção de vocais.
- **Mudança na Compilação para o Aparelho (`Debug` → `Release` Whole-Module) e Redução para < 11 MB (23/11/2026 às 23:12):** Além das otimizações de código, o esquema de execução do Xcode (`DMusic.xcscheme`) e a configuração padrão do projeto foram alterados para compilar e instalar direto no **iPhone de Matheus** em modo **`Release`** (`SWIFT_COMPILATION_MODE = wholemodule`) em vez de `Debug` (`-Onone`):
  - **Tamanho do App Instalado (`15,0 MB` → `9,8 MB`):** Até 23/11/2026 às 22:57, o build `Debug-iphoneos` empacotava `DMusic.debug.dylib` (**14,0 MB** de símbolos de debug e hooks de SwiftUI Previews) + `__preview.dylib` (`34 KB`) + `Assets.car` (`556 KB`) + binário stub (`90 KB`), totalizando **15,0 MB**. Com a virada para `Release-iphoneos` às 23:12, as bibliotecas dinâmicas de debug/preview deixaram de ser embutidas, gerando apenas o binário nativo otimizado (`9,2 MB`) + `Assets.car` (`556 KB`) e reduzindo o pacote final para **9,8 MB** (menos de 11 MB).
  - **Redução Drástica de Energia e CPU (`41%` → `11%`):** Somando a compilação nativa `Release` no iPhone de Matheus ao novo monitor adaptativo (60 Hz só nas janelas críticas de mixagem, sem IPC por tick, `AVAudioUnitReverb` e `AVAudioUnitTimePitch` ociosos em `bypass = true`, barra de progresso isolada e análise local parada no Modo Pouca Energia), o uso de CPU em reprodução contínua despencou de **41% para 11%**.
- **Novo Palco Visual de Capas:** Fim definitivo dos pratos de vinil girando; estreia do palco de meias capas retas de borda a borda com vão central e halo luminoso responsivo no ajuste de BPM e na troca de faixa.
- **Áudio Profissional & Loudness Integrado:** Limiter master no grafo de áudio, curvas de equalização inspiradas no mixer Pioneer DJM-900NXS2 e compensação de volume migrada para norma **ITU-R BS.1770-4 (LUFS)** com cache persistente em disco.
- **Interface Unificada:** Novo painel único de ações (`ActionMenu`), indicador global de carregamento, dock inferior indicando tipo/qualidade do arquivo e sincronização de grade do servidor.

---

### v1.8 — Refinamento de Precisão & Sincronia de Áudio
- **Compensação de Preroll & Alinhamento Sample-Accurate:** Correção da defasagem de 40 ms no disparo do Deck B para eliminação de flamming nas batidas.
- **Verificador de BPM Real no PCM:** Inspeção de áudio decodificado a 0.1 BPM para contornar pequenos arredondamentos de andamento.
- **Smart Shuffler Aprimorado:** Deduplicação inteligente de títulos repetidos na fila e isolamento de pool IA com similaridade acústica.
- **Estabilidade do Sistema de Áudio:** Migração do ciclo de vida de `AVAudioSession` para despacho assíncrono em segundo plano (eliminando avisos `SessionCore`/`AVAudioSession_iOS`) e integração de `AppLogger` contínuo no console.

### v1.7 — Rebrand DMusic, Compensação de Volume & Refinos de Áudio
- **Identidade DMusic:** Renomeação oficial do aplicativo e refatoração de referências internas para **DMusic**.
- **Compensação de Volume nos Ajustes:** Primeira versão do nivelamento automático de ganho com proteção contra clipping.
- ~~**Saída em Passa-Alta com Volume Cheio:** Na curva *Sobrepor* com filtro Passa-Alta na saída, a faixa anterior mantém 100% de volume enquanto o filtro limpa a saída.~~ *(Substituído na v2.1 por decaimento suave em cosseno no terço final para eliminar saídas secas e abruptas).*
- **Resiliência Bluetooth:** `AutomixAudioEngine` preserva o timestamp exato em trocas de rota de áudio (`AVAudioEngineConfigurationChange`), impedindo a faixa de reiniciar do zero.

### v1.6 — Smart Shuffle Acústico (Vetor de Vibe 24D)
- **Extrator Acústico 24D:** Módulo no `mix-analyzer` extraindo 12 coeficientes MFCC, 4 bandas de energia espectral, decomposição harmônica/percussiva (HPSS), brilho, aspereza, contraste espectral e regularidade rítmica com padronização Z-score + normalização L2.
- **Pontuação Multicritério:** Integração de similaridade de Vibe no `SmartShuffler` ponderando BPM (40%), Vibe acústico (30%), Roda de Camelot (22%) e Energia (8%), com exibição da nota nos logs de diagnóstico.

### v1.5 — Design Unificado & Mix DJ Contextual
- **Ajustes Redesenhados:** Interface de configurações padronizada no visual escuro em cards minimalistas alinhados à Fila de Reprodução.
- **Mix DJ Contextual:** Opção de disparar o DJ Mix diretamente no menu de toque longo de qualquer faixa (com opção para mixar o álbum/playlist atual ou toda a biblioteca).
- **MiniPlayer & Camelot:** MiniPlayer refinado e tags da Roda de Camelot padronizadas ao lado da duração em paleta suave sem bordas.
- **CarPlay Universal:** Limpeza de templates legados dedicados, garantindo compatibilidade universal via Now Playing nativo do iOS.

### v1.4 — Mesa DJ Visual & Entradas Beat-on-Beat
- ~~**Palco visual `DJDualJogStageView` com animação de decks girando durante a transição, slider DJ com zona de BPM destacada e exibição de BPM ao vivo.**~~ *(Abolida a animação de pratos de vinil girando e o controle manual deslizante; substituídos na v2.0 pelo palco de meias capas retas e na v2.1 pelo espectrograma Rekordbox).*
- **Detecção `bar_beat`:** Identificação de presença de batida por compasso (35–175 Hz) para transições *beat-on-beat* ou entradas no drop após silêncio vocal.
- **Diagnóstico & Estúdio:** Suporte a bibliotecas longas (1.000+ faixas), correção de saltos de oitava/half-time e painel de diagnóstico (`AutomixLogsView`) com Estúdio Automix.

### v1.3 — Arquitetura Sidecar (`allin1` + `librosa`) & Motor Dual-Deck
- **Pipeline de Análise Estrutural:** Separação instrumental `demucs` (GPU MPS) + segmentação musical `allin1` (`intro`/`verse`/`chorus`/`outro`, beats e downbeats) + Camelot e energia via `librosa`.
- **Servidor Mix Inicial:** Primeiro servidor leve em FastAPI (`:4534`) para ingestão e cálculo de planos de transição por fraseado (*Pair-Wise Phrase Matching*).
- **Motor Dual-Deck 48 kHz:** Motor `AVAudioEngine` estéreo a 48 kHz (`DeckPCMStreamer`), rampa de BPM com `AVAudioUnitTimePitch`, disparo ancorado em `AVAudioTime` e equalizador com Troca de Graves (Bass Swap de `-24 dB`).

### v1.2 — Primeiro Automix Local & Metadados Avançados
- ~~**Análise local via `Accelerate/vDSP` (`TrackAnalysisStore`) para BPM decimal, fase de batida e tonalidade Camelot no próprio aparelho.**~~ *(Abolida na v2.0: a análise no celular causava alto consumo de bateria e aquecimento, sendo substituída pela análise prévia no servidor).*
- **`ArtistParser`:** Separação inteligente de múltiplos artistas por vírgula, permitindo navegação individual por artista e discografia de participações.
- **Novo Visual do Now Playing:** Fundo dinâmico com *ambient blur*, título com *marquee* vai-e-volta estilo Spotify e cabeçalho contextual de navegação.

### v1.1 — Ecossistema Offline & Social
- **Last.fm Nativo:** Autenticação `auth.getMobileSession`, fila offline persistente (`LastFMClient`, `ScrobbleManager`), sanitização rigorosa de tags e regra de 50%/4 minutos.
- **Downloads Offline & Cache:** Downloads locais permanentes sem transcodificação (`DownloadManager`), cache LRU de faixas recentes (`RecentSongsCache`) e cache persistente de capas.
- **Fila Interativa:** `QueueView` com suporte a reorganização manual de músicas por drag-and-drop.
- **Áudio & Conectividade:** Reprodução *gapless* nativa (`AVQueuePlayer`), Sleep Timer configurável e suporte a AirPlay exclusivamente como áudio.

### v1.0 — Base Hi-Res OpenSubsonic
- **Cliente Nativo Hi-Res:** Construído em Swift e SwiftUI puro com Dark Mode nativo conectado ao protocolo OpenSubsonic v1.16.1.
- **Streaming Bit-Perfect:** Reprodução de formatos sem perdas (FLAC, ALAC, AIFF, WAV, M4A, MP3 em `format=raw`).
- **Segurança & Navegação:** Autenticação MD5 + Salt com credenciais salvas no Keychain do iOS; abas *Início*, *Biblioteca* e *Buscar*; MiniPlayer persistente, suporte a áudio em segundo plano e controles na Tela Bloqueada via `MPRemoteCommandCenter`.

---

## Estrutura do Projeto

- `DMusic/Models/` — Modelos OpenSubsonic (`Song`, `Album`, `Artist`, `Playlist`, `PlaybackSource`) e modelos de mixagem (`TransitionPlan`, `CamelotKey`, `ServerTrackMixInfo`).
- `DMusic/Services/` — `SubsonicClient`, `AudioPlayerManager`, `AutomixAudioEngine`, `SmartShuffler`, `GenreFamily`, `GenreAssignments`, `TrackAnalysisStore`, `MixServerClient`, `DownloadManager`, `RecentSongsCache`, `ImageCache`, `LastFMClient`, `ScrobbleManager`, `ArtistParser`, `CacheSettings`.
- `DMusic/ViewModels/` — `AuthViewModel`, `HomeViewModel`, `GenreLibrary`, `LibraryViewModel`, `SearchViewModel`.
- `DMusic/Views/` & `Components/` — Telas e componentes SwiftUI (`NowPlayingView`, `CoverStageView`, `ScrollingSpectrogramView`, `ActionMenu`, `QueueView`, `SettingsView`, `AutomixGuideView`, `LibraryView`, `AlbumDetailView`, `ArtistDetailView`, `PlaylistDetailView`, `LastFMView`, `MiniPlayerView`, `SongRow`, `CoverArtView`, `NerdStatsOverlay`, `TransitionStudioViews`, `AppTheme`, `GenreCoverTile`, `GenreCoversView`, `GenreInventoryView`, `GenrePickerSheet`, `TransitionAuditView`).
- `mix-analyzer/` — Script Python (`analyze_library.py`) para análise estrutural (`allin1` + `demucs`) e extração de vetor de Vibe 24D (`librosa`).
