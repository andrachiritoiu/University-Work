# Lab 5 - Sequelize Database Exercises

This lab introduces you to Sequelize ORM (Object-Relational Mapping) with SQLite.

## Setup

Install dependencies:
```bash
npm install
```

## Exercise Structure

This lab has **10 exercises** divided into two parts:

### Part 1: Model Definition (E1-E3)
Define Sequelize models and their relationships in the `models/` folder.

### Part 2: Querying (E4-E10)
Write query functions in `app.js` to interact with the database.

## Exercises

### E1 - Create User Model (`models/User.js`)
Define a Sequelize model for Users with the following fields:
- `id`: INTEGER, primary key, auto-increment
- `name`: STRING, not null
- `email`: STRING, not null, unique
- `age`: INTEGER, optional
- `createdAt`, `updatedAt`: auto-generated timestamps

### E2 - Create Post Model (`models/Post.js`)
Define a Sequelize model for Posts with the following fields:
- `id`: INTEGER, primary key, auto-increment
- `title`: STRING, not null
- `content`: TEXT, not null
- `published`: BOOLEAN, default false
- `userId`: INTEGER, foreign key to User
- `createdAt`, `updatedAt`: auto-generated timestamps

### E3 - Define Model Associations (`models/index.js`)
Set up the relationships between User and Post:
- A User has many Posts (use alias: 'posts')
- A Post belongs to a User (use alias: 'author')

### E4 - Find First User (`app.js`)
Use `findOne()` to get the first user from the database

### E5 - Find User by Primary Key (`app.js`)
Use `findByPk()` to find a user by their ID

### E6 - Find Users by Multiple IDs (`app.js`)
Use `Op.in` operator for whereIn queries

### E7 - Create a New User (`app.js`)
Use `create()` method to add a new user

### E8 - Update User by ID (`app.js`)
Use `update()` with where clause to modify user data

### E9 - Find User with Their Posts (`app.js`)
Use `include` option to perform a JOIN and get user with their posts

### E10 - Search Posts by Keyword (`app.js`)
Use `Op.or` and `Op.like` operators to search posts by keyword in title or content

## Running Tests

Run the test suite to check your solutions:
```bash
npm test
```

All tests must pass for the assignment to be considered complete.

## Key Concepts Covered

- **Model Definition**: Creating Sequelize models with proper field types and constraints
- **Associations**: Setting up one-to-many relationships between models
- **Basic Queries**: `findOne()`, `findByPk()`, `findAll()`
- **CRUD Operations**: Creating, reading, updating records
- **Query Operators**: `Op.in`, `Op.or`, `Op.like`
- **Joins**: Using `include` to fetch related data

## Resources

- [Sequelize Documentation](https://sequelize.org/docs/v6/)
- [Model Basics](https://sequelize.org/docs/v6/core-concepts/model-basics/)
- [Sequelize Querying](https://sequelize.org/docs/v6/core-concepts/model-querying-basics/)
- [Sequelize Associations](https://sequelize.org/docs/v6/core-concepts/assocs/)

## Estimated Time

This lab should take approximately 1-2 hours to complete.
