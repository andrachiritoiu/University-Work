2 atacuri:
- Denial of Service (DoS)

  O licitație cu trei participanți. Contractul trebuie să returneze banii celor care au pierdut. Dacă încearcă să îi plătească pe toți într-o singură tranzacție, un participant malițios poate bloca întregul proces.

  Soluția: Withdrawal Pattern. Fiecare participant își retrage singur banii.

- Re-entrancy Attack
  
    Problema este ordinea instrucțiunilor. Contractul trimite ETH înainte să actualizeze soldul.



1. Factory Pattern
Acest pattern permite crearea mai multor contracte prin intermediul unui singur contract.

![alt text](image.png)

2. Proxy Pattern – Upgrade-ul contractului

În mod normal, codul unui smart contract deja implementat pe blockchain nu poate fi modificat. Proxy Pattern rezolvă această limitare prin separarea datelor de logică.


- actualizare test -> trebuie sa fie admin
![alt text](image-1.png)

![alt text](image-2.png)

Concluzie: am schimbat logica din V1 în V2 fără să pierd datele și fără să schimb adresa Proxy-ului

- Pasul 6 - ICO (Initial Coin Offering) = o metodă de finanțare în care investitorii oferă ETH în schimbul unor tokenuri

Implementarea ICO-ului folosește un preț exprimat în wei pentru un token întreg. Tokenul ERC20 are 18 zecimale, iar investițiile trebuie să cumpere un număr întreg de tokenuri; la finalizare, tokenurile sunt distribuite investitorilor dacă pragul minim este atins. Dacă pragul nu este atins, investitorii își pot retrage individual ETH-ul, cu soldul resetat înainte de transfer pentru a preveni re-entrancy.

![alt text](image-3.png)


Final:

![alt text](image-4.png)

![alt text](image-5.png)