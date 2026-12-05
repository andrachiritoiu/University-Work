const { DataTypes } = require('sequelize');
const sequelize = require('../database');

/* E1 - Create User Model
 * Define a Sequelize model for Users with the following fields:
 * - id: INTEGER, primary key, auto-increment
 * - name: STRING, not null
 * - email: STRING, not null, unique
 * - age: INTEGER, optional
 * - createdAt: DATE, auto-generated (use timestamps: true)
 * - updatedAt: DATE, auto-generated (use timestamps: true)
 *
 * Use tableName: 'users' in the model options
 *
 */


// sequelize.define(
//   modelName, = numele modelului din .define
//   attributes, =coloanele tabelului
//   options = definesti setarile generale ale modelului
// );

const User = sequelize.define('User', 
{
  id: {//PK
    type: DataTypes.INTEGER,
    primaryKey: true,       
    autoIncrement: true,
  },
  name: {
    type: DataTypes.STRING,
    allowNull: false, 
  },
  email:  {
    type: DataTypes.STRING,
    allowNull: false,
    unique: true,  
  },
  age: {
    type: DataTypes.INTEGER,
    allowNull: true
  },

  //sunt generate automat de  timestamps: true,
  //
  // createdAt: { 
  //   type: DataTypes.DATE, 
  // },
  // updatedAt: { 
  //   type: DataTypes.DATE, 
  // },
},
{
  tableName: 'users',
  timestamps: true,
});

module.exports = User;
