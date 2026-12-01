# Laborator 8 · Policy-Based Reinforcement Learning avansat

Laboratorul 8 continuă introducerea în REINFORCE din laboratorul 7 și extinde analiza la Actor–Critic. Un bandit cu două acțiuni ilustrează relația dintre log-probabilitate, gradient și modificarea politicii. Același exemplu evidențiază efectul baseline-ului asupra varianței estimatorului.

## Ordinea de lucru

| Notebook | Conținut |
| --- | --- |
| [01 · REINFORCE step by step](01_reinforce_step_by_step.ipynb) | Rolul logaritmului în derivarea gradientului, grafice pentru derivate și pentru actualizarea politicii, exemplu episodic și comparație cu Q-learning, SARSA și DQN. |
| [02 · Baseline, avantaj și Actor–Critic](02_actor_critic.ipynb) | Grafice pentru efectul baseline-ului și al semnului avantajului, actualizare TD(0) și antrenare pe `CartPole-v1`. |

Fiecare notebook include exemple numerice, grafice și exerciții cu rezultate de verificare.

## Formularea matematică a metodelor policy-based

### Politica și obiectivul

Politica stocastică $\pi_\theta(a\mid s)$ atribuie o probabilitate fiecărei acțiuni disponibile în starea $s$. Pentru acțiuni discrete, rețeaua produce logiții $z_\theta(s)$, iar transformarea softmax îi convertește în probabilități.

$$
\pi_\theta(a\mid s)=\frac{e^{z_\theta(s)_a}}{\sum_b e^{z_\theta(s)_b}}.
$$

Pentru un episod de $T$ decizii, $r_t$ este recompensa primită după acțiunea $a_t$, iar $\gamma$ este factorul de discount. Returnul $G_t$ însumează recompensele de la decizia $t$ până la sfârșitul episodului. Obiectivul este returnul așteptat de la începutul episodului, cu traiectorii generate de politica curentă.

$$
G_t=\sum_{k=t}^{T-1}\gamma^{k-t}r_k,\qquad
J(\theta)=\mathbb{E}_{\tau\sim p_\theta}[G_0].
$$

### De la obiectiv la gradientul politicii

Sub ipoteza că mediul și distribuția stării inițiale sunt independente de $\theta$, derivata log-probabilității traiectoriei provine din factorii $\pi_\theta(a_t\mid s_t)$. Logaritmul transformă produsul acestor factori într-o sumă. Identitatea $\nabla_\theta p_\theta(\tau)=p_\theta(\tau)\nabla_\theta\log p_\theta(\tau)$ permite estimarea gradientului pe baza traiectoriilor eșantionate.

$$
\begin{aligned}
\nabla_\theta J
&=\mathbb{E}_{\tau\sim p_\theta}\!\left[G_0\sum_{t=0}^{T-1}\nabla_\theta\log\pi_\theta(a_t\mid s_t)\right]\\
&=\mathbb{E}_{\tau\sim p_\theta}\!\left[\sum_{t=0}^{T-1}\gamma^t G_t\,\nabla_\theta\log\pi_\theta(a_t\mid s_t)\right].
\end{aligned}
$$

În a doua expresie, fiecare decizie primește credit din recompensele care o urmează. Recompensele anterioare au contribuție medie zero, deoarece media gradientului log-probabilității, condiționată de istoricul disponibil înaintea deciziei, este zero. Factorul $\gamma^t$ raportează discountul din $G_t$ la începutul episodului.

### Actualizarea REINFORCE

REINFORCE estimează gradientul cu returnurile observate într-un episod. Pentru o traiectorie eșantionată, implementarea minimizează pierderea de mai jos și tratează returnurile ca ponderi fixe în derivare. Semnul minus transformă maximizarea lui $J$ într-un pas de coborâre pe această pierdere.

$$
\mathcal{L}_\tau(\theta)=-\sum_{t=0}^{T-1}\gamma^t G_t\log\pi_\theta(a_t\mid s_t).
$$

Pentru softmax, derivarea expresiei $\log\pi(a\mid s)=z_a-\log\sum_b e^{z_b}$ dă $\partial\log\pi(a\mid s)/\partial z_i=\mathbf{1}[i=a]-\pi(i\mid s)$. În cazul a două acțiuni, dacă $p=\pi(A\mid s)$ și $d=z_A-z_B$, regula lanțului dă $\mathrm{d}(-\log p)/\mathrm{d}d=(-1/p)\,p(1-p)=p-1$. Factorul $1/p$ din derivata logaritmului se simplifică, astfel încât derivata în raport cu $d$ rămâne finită și pentru probabilități apropiate de zero.

În banditul din notebook, politica pornește de la logiții $(0,0)$ și atribuie probabilitatea $0{,}5$ fiecărei acțiuni. Dacă politica eșantionează A și primește recompensa 2, gradientul de ascensiune este $2(0{,}5,-0{,}5)=(1,-1)$. La rata de învățare $0{,}2$, logiții devin $(0{,}2,-0{,}2)$, iar probabilitatea lui A crește la $0{,}5987$. Când politica eșantionează B, probabilitatea lui A scade la $0{,}4502$, deși A are recompensa mai mare. Diferența ilustrează varianța estimatorului calculat dintr-un singur episod.

### Baseline și Actor–Critic

Un baseline $b(s_t)$ permite înlocuirea returnului cu estimarea avantajului $\hat A_t=G_t-b(s_t)$. Deoarece $\sum_a\pi_\theta(a\mid s)\nabla_\theta\log\pi_\theta(a\mid s)=\nabla_\theta 1=0$, scăderea unui baseline care depinde numai de stare păstrează gradientul mediu și poate reduce varianța. În banditul echiprobabil, baseline-ul $1{,}5$ face ca ambele acțiuni să producă același estimator, $(0{,}25,-0{,}25)$.

În Actor–Critic, actorul parametrizat prin $\theta$ reprezintă politica, iar criticul $V_\phi(s_t)$ estimează returnul așteptat sub această politică, pornind din $s_t$. La un pas TD(0), eroarea dintre țintă și estimarea curentă servește drept estimare a avantajului. Ținta unei tranziții neterminale include valoarea estimată a stării următoare.

$$
y_t=r_t+\gamma V_\phi(s_{t+1}),\qquad
\delta_t=y_t-V_\phi(s_t).
$$

La o tranziție terminală, $y_t=r_t$. Actorul folosește $\delta_t$ drept pondere fixă pentru $-\log\pi_\theta(a_t\mid s_t)$, iar criticul minimizează $\frac12(V_\phi(s_t)-y_t)^2$, cu ținta fixă pe durata actualizării. De exemplu, $r_t=1$, $\gamma=0{,}9$, $V_\phi(s_t)=2$ și $V_\phi(s_{t+1})=0{,}5$ dau $y_t=1{,}45$ și $\delta_t=-0{,}55$. Actorul reduce probabilitatea acțiunii eșantionate în exemplul cu doi logiți, iar criticul deplasează estimarea de la 2 către 1,45.

### Legătura cu metodele value-based

REINFORCE actualizează parametrii politicii pentru a crește returnul așteptat. Q-learning actualizează estimarea $Q(s_t,a_t)$ spre o țintă Bellman, $r_t+\gamma\max_a Q(s_{t+1},a)$ pentru o tranziție neterminală, iar politica greedy selectează acțiunea cu valoarea estimată maximă. Actor–Critic păstrează o politică parametrizată și folosește funcția de valoare pentru a estima semnalul de actualizare al actorului.

## Pornire

Comenzile următoare se execută din directorul laboratorului pentru a crea mediul Conda și a porni JupyterLab.

```bash
conda env create -f environment.yml
conda activate irl-lab8
jupyter lab
```

Notebookurile se parcurg în ordinea din tabel, cu execuția celulelor de sus în jos. Fiecare notebook poate rula pe CPU într-un kernel nou.

## Referințe

- Richard S. Sutton și Andrew G. Barto, capitolele 6 și 13 din [Reinforcement Learning: An Introduction](https://mitpress.mit.edu/9780262039246/reinforcement-learning/).
- Farama Foundation, [Handling Time Limits în Gymnasium](https://gymnasium.farama.org/tutorials/gymnasium_basics/handling_time_limits/).
