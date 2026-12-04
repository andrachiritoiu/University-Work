# GraphQL Lab – Books API

## Run

```bash
npm install
npm run db:refresh
npm run dev
```

Endpoint: `http://localhost:3000/graphql` (send `POST` requests with Postman or any GraphQL client).

## Database

The data lives in a SQLite database, in the `database.sqlite` file, managed with [Sequelize](https://sequelize.org/).

| folder / file        | what it contains                                      |
|----------------------|-------------------------------------------------------|
| `config/config.json` | database connection (SQLite, `database.sqlite`)      |
| `migrations/`        | the database structure, built step by step           |
| `models/`            | one Sequelize model per table, plus the associations |
| `seeders/`           | the demo data                                         |
| `refresh.sh`         | deletes the database, runs the migrations and seeders |

`npm run db:refresh` resets the database to the demo data. Stop the server before running it
(the server keeps the old file open), then start it again.

To look inside the database, open `database.sqlite` with [DB Browser for SQLite](https://sqlitebrowser.org/).

`node playground.js` shows the methods Sequelize adds for the `Author` ↔ `Book` association.

## Test users

| username | password   |
|----------|------------|
| admin    | admin123   |
| student  | student123 |

Passwords are stored hashed with `bcrypt`.

## Examples

```graphql
query {
  books { id title year genre author { name } }
}
```

```graphql
mutation {
  login(username: "student", password: "student123")
}
```

Protected operations (`me`, `createBook`) need the token from `login` in a header:

```
Authorization: Bearer <token>
```

```graphql
mutation {
  createBook(input: { title: "The Clean Coder", authorId: 2, genre: PROGRAMMING }) { id title author { name } }
}
```
