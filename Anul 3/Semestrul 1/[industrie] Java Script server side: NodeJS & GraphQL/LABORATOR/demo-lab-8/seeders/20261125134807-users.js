'use strict';
const bcrypt = require('bcrypt');

/** @type {import('sequelize-cli').Migration} */
module.exports = {
  async up (queryInterface, Sequelize) {
    const users = [
      { id: 1, username: 'admin', password: 'admin123', role: 'admin' },
      { id: 2, username: 'student', password: 'student123', role: 'student' },
    ];
    const now = new Date();

    await queryInterface.bulkInsert(
      'Users',
      users.map((user) => ({
        ...user,
        password: bcrypt.hashSync(user.password, 10),
        createdAt: now,
        updatedAt: now,
      }))
    );
  },

  async down (queryInterface, Sequelize) {
    await queryInterface.bulkDelete('Users', null, {});
  }
};
