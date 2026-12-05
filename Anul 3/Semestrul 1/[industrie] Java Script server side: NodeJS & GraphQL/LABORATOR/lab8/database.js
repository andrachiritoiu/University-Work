const { Sequelize } = require('sequelize');

// Initialize Sequelize with SQLite in-memory database
// This is perfect for testing environments and GitHub Actions
const sequelize = new Sequelize({
  dialect: 'sqlite',
  storage: ':memory:', // Use in-memory database
  logging: false, // Disable SQL query logging
});

module.exports = sequelize;
