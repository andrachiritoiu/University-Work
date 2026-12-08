- step 2

bob incerca sa platesca mai putin -> eroare

![alt text](image.png)


plateste cat trebuie

![alt text](image-1.png)



De ce functioneaza drawWinner() daca pretul ETH este invechit?
Pentru ca alegerea castigatorului nu are nevoie sa converteasca USD in ETH. Pretul era necesar la cumpararea biletelor, nu la extragere

![alt text](image-2.png)


Testele:

![alt text](image-3.png)



- step 3 -  de ce block.timestamp nu este sigur

putem prezice urmatorii castigatori

![alt text](image-4.png)



Atacul:

![alt text](image-5.png)


- step 4 - testarea Chainlink VRF

![alt text](image-6.png)

![alt text](image-7.png)


- step 5 - simularea completa a Chainlink VRF pe Anvil

![alt text](image-8.png)

![alt text](image-9.png)



Extragerea este in curs:

![alt text](image-10.png)


A castigat Bob:

![alt text](image-11.png)


![alt text](image-12.png)



- ex 1 - Price Feeds

//1.1 Rambursarea ETH platit in plus
Surplusul este creditat in `refunds`, nu adaugat in pot. `claimRefund()` foloseste withdrawal pattern, evitand reentrancy si blocarea cumpararii daca transferul catre utilizator esueaza

![alt text](image-13.png)




//1.2 Cumpararea mai multor bilete
`buyTickets(count)` foloseste un singur pret si adauga cate o intrare in `players` pentru fiecare bilet. Pastrarea intrarilor pe runde permite settlement cu cost constant, fara stergerea listei

![alt text](image-14.png)



//1.3 Precizia feed-ului
Preturile sunt normalizate la 18 zecimale. Testele verifica feed-uri cu 18 si 20 de zecimale

![alt text](image-15.png)



//1.4 Timestamp in viitor
Un `updatedAt` mai mare decat `block.timestamp` este respins explicit, altfel scaderea timestamp-urilor ar da underflow

![alt text](image-16.png)


//1.5 Manipularea pretului prin flash loan
Atacatorul imprumuta fonduri, schimba temporar rezervele pool-ului si obtine un pret spot fals. Cumpara bilete sub pretul real, apoi inverseaza schimbul si ramburseaza imprumutul in aceeasi tranzactie
Protectie: TWAP sau oracle agregat, plus verificari de vechime si deviatie


- ex 2 - Randomness

//2.1 block.prevrandao
`PrevrandaoBetting` foloseste `block.prevrandao`. Testul schimba valoarea pe bloc si arata ca atacul conditionat reuseste

![alt text](image-17.png)


//2.2 blockhash
`BlockhashBetting` foloseste hash-ul blocului anterior. Testul schimba hash-ul pe bloc si arata ca atacul conditionat reuseste

![alt text](image-18.png)



//2.3 Restrictie tx.origin
`require(msg.sender == tx.origin)` blocheaza apelul prin `TimestampAttacker`, dar un EOA poate calcula castigatorul off-chain si apela doar intr-un bloc favorabil. Restrictia exclude smart wallet-urile, multisig-urile si relayer-ele

![alt text](image-19.png)


//2.4 Commit-reveal
Participantii publica hash-ul secretului la cumpararea biletului, apoi dezvaluie secretul. Ultimul poate compara XOR-ul cu si fara secretul sau si poate refuza dezvaluirea. Un depozit pierdut la nerevelare face atacul costisitor, dar nu il elimina daca premiul posibil este mai mare

![alt text](image-20.png)


- ex 3 - Chainlink VRF

//3.1 Callback cu gas insuficient
Mock-ul nu da revert. Evenimentul `RandomWordsFulfilled` are `success=false`, iar contractul ramane in `Drawing`, runda 1, fara castigator

![alt text](image-21.png)


//3.2 Relansarea cererii
Oricine poate apela `retryDraw()` dupa 24 de ore fara raspuns. Timeout-ul impiedica relansarile rapide pentru a cauta rezultate favorabile. Dupa primirea raspunsului, starea nu mai permite relansarea

![alt text](image-22.png)


//3.3 Gas pentru settlement
`forge test --gas-report` masoara aproximativ 252181 gas pentru 4 bilete si 252049 pentru 50 si 200. Dupa optimizare, 500000 gas este suficient pana la 200 de bilete. `playersByRound` pastreaza istoricul, iar `_settle` acceseaza direct biletele castigatoare fara iterare sau stergere

![alt text](image-23.png)

![alt text](image-24.png)


//3.4 Al doilea premiu
VRF cere doua cuvinte; al doilea selecteaza un bilet diferit si primeste 20% din pot

![alt text](image-25.png)


//3.5 Plata nativa
Cererea foloseste `nativePayment: true`, iar mock-ul este alimentat cu `fundSubscriptionWithNative`

![alt text](image-26.png)


//3.6 Confirmarile VRF
Mai multe confirmari reduc riscul ca reorganizarea sa schimbe blocul cererii. Cu zero confirmari, un validator poate reorganiza sau cenzura cererea dupa ce afla rezultatul si poate incerca o extragere noua


- ex4 - Aplicatia completa

//4.1 Pariuri heads/tails
Contractul accepta mize individuale intre 5 si 100 USD si converteste suma in ETH folosind feed-ul Chainlink. Chainlink VRF alege rezultatul, iar castigatorii isi pot retrage cota proportionala cu miza USD

![alt text](image-27.png)


//4.2 Comision si runda fara castigatori
Comisionul de 2% se aplica mizelor noi o singura data. Daca partea extrasa nu are pariuri, comisionul este creditat proprietarului, iar restul potului se reporteaza

![alt text](image-28.png)


//4.3 Retrageri si solvabilitate
Castigurile, rambursarile si comisionul se retrag separat. Mizele curente, potul reportat si soldurile neretrase sunt incluse in `totalOwed`


Teste:

![alt text](image-29.png)
